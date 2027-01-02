import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_trigger.dart';
import '../phone/mac_presence.dart';
import '../phone/server_unreachable_notice.dart';
import '../ui/verdict_header.dart';
import 'factory_report.dart';

/// What the software factory is using on the Mac, and stopping one owner of it.
class const FactoryProcessesScreen({
  super.key,
  required final DeployTrigger trigger,
}) extends StatefulWidget {
  @override
  State<FactoryProcessesScreen> createState() => _FactoryProcessesScreenState();
}

class _FactoryProcessesScreenState() extends State<FactoryProcessesScreen> {
  FactoryReport? _report;
  Object? _loadError;
  Timer? _reportPoll;
  bool _isStopping = false;

  @override
  void initState() {
    super.initState();
    // Each report costs the Mac a couple of seconds of work.
    _reportPoll = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_loadReport()),
    );
    unawaited(_loadReport());
  }

  @override
  void dispose() {
    _reportPoll?.cancel();
    super.dispose();
  }

  Future<void> _loadReport() async {
    try {
      final FactoryReport report = await widget.trigger.fetchFactoryVitals();
      if (!mounted) return;
      setState(() {
        _report = report;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error);
    }
  }

  Future<void> _stop(FactoryOwner owner) async {
    final bool isConfirmed = await context.confirm(
      title: 'Stop ${owner.name}?',
      message: 'What it was doing is cut off.',
      actionLabel: 'Stop',
      isDestructive: true,
    );
    if (!isConfirmed || !mounted) return;
    setState(() => _isStopping = true);
    try {
      await widget.trigger.stopFactory(ownerId: owner.id);
    } catch (error, stackTrace) {
      errorBus.add(AppError('Stop factory work', error, stackTrace));
    }
    await _loadReport();
    if (mounted) setState(() => _isStopping = false);
  }

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: ELayout.feedContentMaxWidth,
      appBar: const EAppHeader(eyebrow: 'Factory', title: 'Processes'),
      body: _body(),
    );
  }

  Widget _body() {
    final FactoryReport? report = _report;
    if (report == null) {
      if (_loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return ServerLoadFailureView(
        screenName: 'Processes',
        error: _loadError!,
        onRetry: () => unawaited(_loadReport()),
      );
    }
    return EPullToRefresh(
      onRefresh: _loadReport,
      child: EPageScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _verdict(report),
            ELayout.vSpace.md,
            if (report.owners.isNotEmpty || report.bootedSimulators.isNotEmpty)
              _running(report),
          ],
        ),
      ),
    );
  }

  Widget _verdict(FactoryReport report) {
    final bool isFine = report.warnings.isEmpty;
    return VerdictHeader(
      icon: isFine ? Icons.check_rounded : Icons.priority_high_rounded,
      tone: isFine ? EStatusTone.success : EStatusTone.danger,
      verdict: isFine
          ? 'Nothing is straining the Mac'
          : report.warnings.join(' · '),
      caption: [
        'Load ${report.load}',
        if (report.gpuPercent != null) 'GPU ${report.gpuPercent}%',
        '${report.freeDiskGB} GB free',
        ...report.gpuApps.take(2),
      ].join(' · '),
    );
  }

  Widget _running(FactoryReport report) {
    return ECard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ELayout.spaceMd,
        children: [
          for (final owner in report.owners) _ownerRow(owner),
          for (final simulator in report.bootedSimulators)
            Text('Booted simulator: $simulator', style: EText.caption),
        ],
      ),
    );
  }

  Widget _ownerRow(FactoryOwner owner) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(owner.name, style: EText.body.medium),
              Text(
                '${owner.cpuPercent}% CPU · ${owner.memoryMB} MB · '
                '${owner.processCount} processes',
                style: EText.caption,
              ),
            ],
          ),
        ),
        if (owner.isStoppable)
          NeedsMac(
            child: TextButton(
              onPressed: _isStopping ? null : () => _stop(owner),
              child: const Text('Stop'),
            ),
          ),
      ],
    );
  }
}
