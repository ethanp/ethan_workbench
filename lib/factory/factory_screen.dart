import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../deploy/deploy_trigger.dart';
import '../phone/deploy_http_client.dart';
import '../phone/server_unreachable_notice.dart';
import '../ui/verdict_header.dart';
import 'factory_report.dart';

/// What the software factory is using on the Mac, and stopping it.
class const FactoryScreen({
  super.key,
  required final DeployTrigger trigger,

  /// Called when the number of warnings changes, for the count on the tab.
  final ValueChanged<int>? onWarningCountChanged,
}) extends StatefulWidget {
  @override
  State<FactoryScreen> createState() => _FactoryScreenState();
}

class _FactoryScreenState() extends State<FactoryScreen> {
  /// Each report costs the Mac a couple of seconds of work.
  static const _timeBetweenReports = Duration(seconds: 30);

  FactoryReport? _report;
  Object? _loadError;
  Timer? _reportPoll;
  bool _isActing = false;
  int _warningCount = 0;

  @override
  void initState() {
    super.initState();
    _reportPoll = Timer.periodic(
      _timeBetweenReports,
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
      final FactoryReport report = await widget.trigger.fetchFactoryReport();
      if (!mounted) return;
      setState(() {
        _report = report;
        _loadError = null;
      });
      if (report.warnings.length == _warningCount) return;
      _warningCount = report.warnings.length;
      widget.onWarningCountChanged?.call(_warningCount);
    } on ServerRequestException catch (error) {
      if (!mounted) return;
      if (error.isUnauthorized) {
        _reportPoll?.cancel();
        await widget.trigger.onUnauthorized?.call();
        return;
      }
      setState(() => _loadError = error);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error);
    }
  }

  Future<void> _act(String name, Future<void> Function() action) async {
    setState(() => _isActing = true);
    try {
      await action();
    } catch (error, stackTrace) {
      errorBus.add(AppError(name, error, stackTrace));
    }
    await _loadReport();
    if (mounted) setState(() => _isActing = false);
  }

  Future<void> _stop({FactoryOwner? owner}) async {
    final bool isConfirmed = await context.confirm(
      title: owner == null ? 'Stop all work?' : 'Stop ${owner.name}?',
      message: owner == null
          ? 'Ends background sessions, deploys, local runs, leftover builds '
                'and booted simulators, and starts nothing new until you '
                'resume. Interactive sessions and Workbench stay.'
          : 'What it was doing is cut off.',
      actionLabel: 'Stop',
      isDestructive: true,
    );
    if (!isConfirmed || !mounted) return;
    await _act(
      'Stop factory work',
      () => widget.trigger.stopFactory(ownerId: owner?.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: ELayout.feedContentMaxWidth,
      appBar: const EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'Factory',
      ),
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
        screenName: 'Factory',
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
            ELayout.vSpace.sm,
            _controls(report),
            ELayout.vSpace.md,
            if (report.owners.isNotEmpty ||
                report.bootedSimulators.isNotEmpty)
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
          ? (report.isPaused ? 'Paused' : 'Nothing is straining the Mac')
          : report.warnings.join(' · '),
      caption: [
        'Load ${report.load}',
        if (report.gpuPercent != null) 'GPU ${report.gpuPercent}%',
        '${report.freeDiskGB} GB free',
        ...report.gpuApps.take(2),
      ].join(' · '),
    );
  }

  Widget _controls(FactoryReport report) {
    return Wrap(
      spacing: ELayout.spaceSm,
      children: [
        FilledButton.tonal(
          onPressed: _isActing
              ? null
              : () => _act(
                  report.isPaused ? 'Resume factory' : 'Pause factory',
                  report.isPaused
                      ? widget.trigger.resumeFactory
                      : widget.trigger.pauseFactory,
                ),
          child: Text(report.isPaused ? 'Resume' : 'Pause'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: EColors.danger),
          onPressed: _isActing ? null : _stop,
          child: const Text('Stop all work'),
        ),
      ],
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
          TextButton(
            onPressed: _isActing ? null : () => _stop(owner: owner),
            child: const Text('Stop'),
          ),
      ],
    );
  }
}
