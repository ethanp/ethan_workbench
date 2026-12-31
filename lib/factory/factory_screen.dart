import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../agents/agent_work.dart';
import '../app_identity.dart';
import '../deploy/deploy_batch.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/deploys_screen.dart';
import '../feedback/feedback_reading.dart';
import '../feedback/received_feedback.dart';
import '../phone/deploy_http_client.dart';
import '../phone/server_unreachable_notice.dart';
import '../projects/active_deploy_watch.dart';
import '../projects/project_app_icon_tile.dart';
import '../projects/workbench_project.dart';
import 'factory_lanes.dart';
import 'factory_line.dart';
import 'factory_pipeline.dart';
import 'factory_processes_screen.dart';
import 'factory_report.dart';

const _log = ELogger('FactoryScreen');

/// Where each app's work stands between being asked for and being installed,
/// what is holding it up, and pausing or stopping it. The deploy queue and past
/// deploys open from here as [DeploysScreen].
class const FactoryScreen({
  super.key,
  required final DeployTrigger trigger,
  required final FeedbackService feedbackService,

  /// Called when the count on the Factory tab changes: warnings and failed
  /// deploys in the latest batch, or with neither, the deploys ongoing and
  /// waiting.
  final ValueChanged<ETabBadge>? onTabBadgeChanged,
  final DateTime Function() clock = DateTime.now,
}) extends StatefulWidget {
  @override
  State<FactoryScreen> createState() => _FactoryScreenState();
}

class _FactoryScreenState() extends State<FactoryScreen> {
  /// Narrower than this, a column per stage is too narrow for a change's name,
  /// and the pipeline is one line down the screen.
  static const _narrowestForColumns = 760.0;

  /// Each report costs the Mac a couple of seconds of work.
  static const _timeBetweenLoads = Duration(seconds: 30);

  FactoryReport? _report;
  FactoryPipeline? _pipeline;
  Object? _loadError;

  /// Set while the feedback service cannot be read, so its items are missing.
  Object? _feedbackError;
  Timer? _pipelinePoll;
  bool _isActing = false;
  ETabBadge _tabBadge = const ETabBadge(
    count: 0,
    meaning: ETabBadgeMeaning.inProgress,
  );
  List<ReceivedFeedback> _feedback = const [];
  List<DeployRunRecord> _history = const [];
  List<AgentWork> _agents = const [];

  /// The deploy queue as it moves, well ahead of the next report.
  late final ActiveDeployWatch _activeDeploy;

  /// Read once and on a pull to refresh: the list carries every icon.
  List<WorkbenchProject>? _projects;

  @override
  void initState() {
    super.initState();
    _activeDeploy = ActiveDeployWatch(
      trigger: widget.trigger,
      onActiveDeployChanged: () => unawaited(_followDeployQueue()),
    )..start();
    _pipelinePoll = Timer.periodic(
      _timeBetweenLoads,
      (_) => unawaited(_load()),
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_activeDeploy.dispose());
    _pipelinePoll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (
        FactoryReport report,
        _,
        _,
        OpenAgents openAgents,
        List<WorkbenchProject> projects,
        _,
      ) = await (
        widget.trigger.fetchFactoryReport(),
        _activeDeploy.refresh(),
        _loadHistory(),
        widget.trigger.fetchOpenAgents(),
        _loadProjects(),
        _loadFeedback(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _report = report;
        _agents = openAgents.agents;
        _projects = projects;
        _loadError = null;
        _readPipeline();
      });
      _reportTabBadge();
    } on ParallelWaitError catch (failed) {
      final AsyncError first = <AsyncError?>[
        failed.errors.$1,
        failed.errors.$2,
        failed.errors.$3,
        failed.errors.$4,
        failed.errors.$5,
        failed.errors.$6,
      ].nonNulls.first;
      await _showLoadError(first.error);
    }
  }

  Future<void> _loadHistory() async =>
      _history = await widget.trigger.listDeployHistory();

  /// Redraws for a deploy that joined, moved or ended, without a new report.
  Future<void> _followDeployQueue() async {
    if (!mounted) return;
    try {
      await _loadHistory();
    } catch (error, stackTrace) {
      _log.warn('Could not read past deploys', error, stackTrace);
    }
    if (!mounted) return;
    setState(_readPipeline);
    _reportTabBadge();
  }

  void _readPipeline() {
    final FactoryReport? report = _report;
    if (report == null) return;
    _pipeline = FactoryPipeline.from(
      feedback: _feedback,
      report: report,
      queue: DeployQueue(
        active: _activeDeploy.ongoingJobs,
        waiting: _activeDeploy.waiting,
      ),
      history: _history,
      agents: _agents,
      projects: _projects ?? const [],
      now: widget.clock(),
    );
  }

  int get _failedDeployCount =>
      DeployBatch.newestFirst(_history).firstOrNull?.failedRuns.length ?? 0;

  void _reportTabBadge() {
    final int needsAttention =
        (_report?.warnings.length ?? 0) + _failedDeployCount;
    final tabBadge = needsAttention > 0
        ? ETabBadge(
            count: needsAttention,
            meaning: ETabBadgeMeaning.needsAttention,
          )
        : ETabBadge(
            count: _activeDeploy.jobsInQueue,
            meaning: ETabBadgeMeaning.inProgress,
          );
    if (tabBadge.count == _tabBadge.count &&
        tabBadge.meaning == _tabBadge.meaning) {
      return;
    }
    _tabBadge = tabBadge;
    widget.onTabBadgeChanged?.call(tabBadge);
  }

  Future<List<WorkbenchProject>> _loadProjects() async =>
      _projects ??= await widget.trigger.listProjects();

  Future<void> _reload() {
    _projects = null;
    return _load();
  }

  /// Keeps what was last read when the service cannot be, and says so.
  Future<void> _loadFeedback() async {
    try {
      _feedback = await widget.feedbackService.fetchReceived();
      _feedbackError = null;
    } on FeedbackServiceUnreachable catch (error) {
      _feedbackError = error;
    } on FeedbackRefused catch (error) {
      _feedbackError = error;
    }
  }

  Future<void> _showLoadError(Object error) async {
    if (!mounted) return;
    if (error is ServerRequestException && error.isUnauthorized) {
      _pipelinePoll?.cancel();
      await widget.trigger.onUnauthorized?.call();
      return;
    }
    setState(() => _loadError = error);
  }

  Future<void> _act(String name, Future<void> Function() action) async {
    setState(() => _isActing = true);
    try {
      await action();
    } catch (error, stackTrace) {
      errorBus.add(AppError(name, error, stackTrace));
    }
    await _load();
    if (mounted) setState(() => _isActing = false);
  }

  Future<void> _stopAllWork() async {
    final bool isConfirmed = await context.confirm(
      title: 'Stop all work?',
      message:
          'Ends background sessions, deploys, local runs, leftover builds '
          'and booted simulators, and starts nothing new until you resume. '
          'Interactive sessions and Workbench stay.',
      actionLabel: 'Stop',
      isDestructive: true,
    );
    if (!isConfirmed || !mounted) return;
    await _act('Stop factory work', widget.trigger.stopFactory);
  }

  void _showDeploysScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeploysScreen(trigger: widget.trigger),
      ),
    );
  }

  void _showProcessesScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FactoryProcessesScreen(trigger: widget.trigger),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isOneLine = constraints.maxWidth < _narrowestForColumns;
        return EScaffoldShell(
          contentMaxWidth: 1200,
          appBar: EAppHeader(
            eyebrow: AppIdentity.displayName,
            title: 'Factory',
            actions: [
              if (isOneLine && _report != null) _controlsMenu(_report!),
            ],
          ),
          body: _body(isOneLine: isOneLine),
        );
      },
    );
  }

  Widget _body({required bool isOneLine}) {
    final FactoryReport? report = _report;
    if (report == null) {
      if (_loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return ServerLoadFailureView(
        screenName: 'Factory',
        error: _loadError!,
        onRetry: () => unawaited(_load()),
      );
    }
    final FactoryPipeline pipeline = _pipeline!;
    return EPullToRefresh(
      onRefresh: _reload,
      child: EPageScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isOneLine) ...[
              _lineSummary(pipeline, report),
              ELayout.vSpace.md,
              FactoryLine(
                pipeline: pipeline,
                onDeploysSelected: _showDeploysScreen,
              ),
            ] else ...[
              _columnsSummary(pipeline, report),
              ELayout.vSpace.md,
              if (pipeline.lanes.isNotEmpty) FactoryLanes(pipeline: pipeline),
            ],
            if (pipeline.installedToday.isNotEmpty) ...[
              ELayout.vSpace.lg,
              _installedToday(pipeline.installedToday),
            ],
          ],
        ),
      ),
    );
  }

  Widget _lineSummary(FactoryPipeline pipeline, FactoryReport report) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(pipeline.lineHeadline, style: FactoryText.lineHeadline),
        if (pipeline.lineSummary.isNotEmpty)
          Text(pipeline.lineSummary, style: FactoryText.lineSummary),
        ..._problems(report, style: FactoryText.lineSummary),
      ],
    );
  }

  Widget _columnsSummary(FactoryPipeline pipeline, FactoryReport report) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: ELayout.spaceLg,
      runSpacing: ELayout.spaceSm,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(pipeline.headline, style: FactoryText.headline),
            Text(pipeline.chokepointNote, style: FactoryText.summary),
            ..._problems(report, style: FactoryText.summary),
          ],
        ),
        _controls(report),
      ],
    );
  }

  List<Widget> _problems(FactoryReport report, {required TextStyle style}) {
    return [
      for (final problem in [
        ...report.warnings,
        if (report.isPaused) 'Paused: nothing new starts',
        if (_feedbackError != null)
          'Feedback is missing: its service cannot be read',
        if (_loadError != null) 'Out of date: the last refresh failed',
      ])
        Text(problem, style: style.copyWith(color: EColors.danger)),
      if (_failedDeployCount > 0)
        InkWell(
          onTap: _showDeploysScreen,
          child: Text(
            '$_failedDeployCount '
            '${_failedDeployCount == 1 ? 'deploy' : 'deploys'} failed ›',
            style: style.copyWith(color: EColors.danger),
          ),
        ),
    ];
  }

  String _machineFigures(FactoryReport report) =>
      'Load ${report.load} · ${report.freeDiskGB} GB free · '
      '${_pipeline!.workingSessionCount} of '
      '${report.feedbackSessionLimit} sessions';

  Future<void> _togglePause(FactoryReport report) => _act(
    report.isPaused ? 'Resume factory' : 'Pause factory',
    report.isPaused
        ? widget.trigger.resumeFactory
        : widget.trigger.pauseFactory,
  );

  Widget _controlsMenu(FactoryReport report) {
    return PopupMenuButton<Future<void> Function()>(
      tooltip: 'Factory controls',
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: (command) => unawaited(command()),
      itemBuilder: (context) => [
        PopupMenuItem(
          enabled: false,
          child: Text(_machineFigures(report), style: FactoryText.summary),
        ),
        PopupMenuItem(
          enabled: !_isActing,
          value: () => _togglePause(report),
          child: Text(
            report.isPaused ? 'Resume' : 'Pause',
            style: FactoryText.control,
          ),
        ),
        PopupMenuItem(
          enabled: !_isActing,
          value: _stopAllWork,
          child: Text(
            'Stop all work',
            style: FactoryText.control.copyWith(color: EColors.danger),
          ),
        ),
        PopupMenuItem(
          value: () async => _showProcessesScreen(),
          child: Text('Processes ›', style: FactoryText.control),
        ),
      ],
    );
  }

  Widget _controls(FactoryReport report) {
    return Wrap(
      spacing: ELayout.spaceSm,
      runSpacing: ELayout.spaceXs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(_machineFigures(report), style: FactoryText.summary),
        // One unit, so a narrow screen never strands a button on its own line.
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: ELayout.spaceSm,
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(textStyle: FactoryText.control),
              onPressed: _isActing ? null : () => _togglePause(report),
              child: Text(report.isPaused ? 'Resume' : 'Pause'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: EColors.danger,
                textStyle: FactoryText.control,
              ),
              onPressed: _isActing ? null : _stopAllWork,
              child: const Text('Stop all work'),
            ),
            TextButton(
              style: TextButton.styleFrom(textStyle: FactoryText.control),
              onPressed: _showDeploysScreen,
              child: const Text('Deploys ›'),
            ),
            TextButton(
              style: TextButton.styleFrom(textStyle: FactoryText.control),
              onPressed: _showProcessesScreen,
              child: const Text('Processes ›'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _installedToday(List<InstalledToday> installed) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ELayout.spaceSm,
      children: [
        Text('Installed today', style: FactoryText.sectionTitle),
        Wrap(
          spacing: ELayout.spaceSm,
          runSpacing: ELayout.spaceSm,
          children: [for (final app in installed) _installedChip(app)],
        ),
      ],
    );
  }

  Widget _installedChip(InstalledToday installed) {
    return Container(
      decoration: BoxDecoration(
        color: EColors.surface,
        borderRadius: BorderRadius.circular(ELayout.radiusSm),
        border: Border.all(color: EColors.border),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          ProjectAppIconTile(iconPngBytes: installed.iconPngBytes, size: 16),
          Text(
            '${installed.app} · ${installed.changeCount} '
            '${installed.changeCount == 1 ? 'change' : 'changes'} · '
            '${FactoryPipeline.clock(installed.lastAt)}',
            style: FactoryText.installedChip,
          ),
        ],
      ),
    );
  }
}
