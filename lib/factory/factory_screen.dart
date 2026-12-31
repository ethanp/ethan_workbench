import 'dart:async';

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
import '../feedback/received_feedback_feed.dart';
import '../phone/deploy_http_client.dart';
import '../phone/server_unreachable_notice.dart';
import '../projects/active_deploy_watch.dart';
import '../projects/workbench_project.dart';
import 'factory_floor.dart';
import 'factory_gantt.dart';
import 'factory_line.dart';
import 'factory_machine_band.dart';
import 'factory_pipeline.dart';
import 'factory_processes_screen.dart';
import 'factory_report.dart';
import 'factory_style.dart';

const _log = ELogger('FactoryScreen');

/// Where each change stands between being asked for and being resolved, what
/// is holding it up, what each session bay turned out, and closing intake or
/// stopping it all. The deploy queue and past
/// deploys open from here as [DeploysScreen].
class const FactoryScreen({
  super.key,
  required final DeployTrigger trigger,
  required final ReceivedFeedbackFeed feed,

  /// Called when the count on the Factory tab changes: warnings, an overloaded
  /// processor and failed deploys in the latest batch, or with none of these,
  /// the deploys ongoing and waiting.
  final ValueChanged<ETabBadge>? onTabBadgeChanged,
  final DateTime Function() clock = DateTime.now,
}) extends StatefulWidget {
  @override
  State<FactoryScreen> createState() => _FactoryScreenState();
}

class _FactoryScreenState() extends State<FactoryScreen> {
  /// Narrower than this, a station per stage is too narrow for a change's name,
  /// and the pipeline is one line down the screen.
  static const _narrowestForFloor = 920.0;

  /// Each report costs the Mac a couple of seconds of work.
  static const _timeBetweenLoads = Duration(seconds: 30);

  FactoryReport? _report;
  FactoryPipeline? _pipeline;
  Object? _loadError;

  Timer? _pipelinePoll;
  bool _isActing = false;
  ETabBadge _tabBadge = const ETabBadge(
    count: 0,
    meaning: ETabBadgeMeaning.inProgress,
  );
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
    widget.feed.addListener(_followFeedback);
    _pipelinePoll = Timer.periodic(
      _timeBetweenLoads,
      (_) => unawaited(_load()),
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.feed.removeListener(_followFeedback);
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
        widget.feed.refresh(),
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

  /// Moves items as soon as the feed hears of them, without a new report.
  void _followFeedback() {
    if (mounted) setState(_readPipeline);
  }

  void _readPipeline() {
    final FactoryReport? report = _report;
    if (report == null) return;
    _pipeline = FactoryPipeline.from(
      feedback: widget.feed.received ?? const [],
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
        (_report?.warnings.length ?? 0) +
        (_report?.utilizationZone == UtilizationZone.overloaded ? 1 : 0) +
        _failedDeployCount;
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
      title: 'Emergency stop?',
      message:
          'Ends background sessions, deploys, local runs, leftover builds '
          'and booted simulators, and starts nothing new until you open '
          'intake. Interactive sessions and Workbench stay.',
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
        final bool isOneLine = constraints.maxWidth < _narrowestForFloor;
        return EScaffoldShell(
          contentMaxWidth: 1200,
          appBar: EAppHeader(
            eyebrow: AppIdentity.displayName,
            title: 'Factory',
            actions: [
              if (isOneLine && _report != null) _processesLink(),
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
            if (isOneLine)
              ..._line(pipeline, report)
            else
              ..._floor(pipeline, report),
            ELayout.vSpace.md,
            FactoryMachineBand(
              report: report,
              onStopSelected: _isActing ? null : _stopAllWork,
            ),
            if (pipeline.timeline.bays.isNotEmpty) ...[
              ELayout.vSpace.lg,
              FactoryGantt(
                timeline: pipeline.timeline,
                bayLimit: report.feedbackSessionLimit,
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _line(FactoryPipeline pipeline, FactoryReport report) => [
    Text(pipeline.lineHeadline, style: FactoryText.lineHeadline),
    if (pipeline.lineSummary.isNotEmpty)
      Text(pipeline.lineSummary, style: FactoryText.lineSummary),
    ..._problems(report, style: FactoryText.lineSummary),
    Row(
      children: [
        Expanded(
          child: Text(
            report.isPaused
                ? 'Intake closed: nothing new starts'
                : 'Intake open: closing it starts nothing new',
            style: FactoryText.summary,
          ),
        ),
        Switch(
          value: !report.isPaused,
          activeTrackColor: EColors.success,
          onChanged: _isActing
              ? null
              : (_) => unawaited(_togglePause(report)),
        ),
      ],
    ),
    FactoryLine(pipeline: pipeline, onDeploysSelected: _showDeploysScreen),
  ];

  List<Widget> _floor(FactoryPipeline pipeline, FactoryReport report) => [
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(pipeline.headline, style: FactoryText.headline),
              Text(pipeline.chokepointNote, style: FactoryText.summary),
              ..._problems(report, style: FactoryText.summary),
            ],
          ),
        ),
        _processesLink(),
      ],
    ),
    ELayout.vSpace.md,
    FactoryFloor(
      pipeline: pipeline,
      report: report,
      onIntakeToggled: _isActing
          ? null
          : () => unawaited(_togglePause(report)),
      onDeploysSelected: _showDeploysScreen,
    ),
  ];

  Widget _processesLink() {
    return TextButton(
      style: TextButton.styleFrom(textStyle: FactoryText.control),
      onPressed: _showProcessesScreen,
      child: const Text('Processes ›'),
    );
  }

  List<Widget> _problems(FactoryReport report, {required TextStyle style}) {
    return [
      for (final problem in [
        ...report.warnings,
        if (report.isPaused) 'Intake is closed: nothing new starts',
        if (widget.feed.loadError != null)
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

  Future<void> _togglePause(FactoryReport report) => _act(
    report.isPaused ? 'Resume factory' : 'Pause factory',
    report.isPaused
        ? widget.trigger.resumeFactory
        : widget.trigger.pauseFactory,
  );
}
