import 'dart:async';

import 'package:clock/clock.dart' as system;
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../agents/agent_work.dart';
import '../app_identity.dart';
import '../campaigns/campaign_requests.dart';
import '../campaigns/campaigns_card.dart';
import '../campaigns/new_campaign_dialog.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/deploys_screen.dart';
import '../feedback/received_feedback.dart';
import '../feedback/received_feedback_feed.dart';
import '../feedback_service/campaign.dart';
import '../idle_cycle/idle_cycles_status.dart';
import '../phone/deploy_http_client.dart';
import '../phone/server_unreachable_notice.dart';
import '../projects/active_deploy_watch.dart';
import '../projects/workbench_project.dart';
import 'factory_floor.dart';
import 'factory_pipeline.dart';
import 'factory_report.dart';
import 'factory_style.dart';
import 'factory_timeline_record.dart';
import 'release_train.dart';
import 'release_train_card.dart';
import 'release_train_panel.dart';
import 'release_train_screen.dart';

const _log = ELogger('FactoryScreen');

/// Where each change stands between being asked for and being resolved, what
/// is holding it up, what each session bay turned out, and closing intake or
/// stopping it all. The deploy queue and past
/// deploys open from here as [DeploysScreen].
class const FactoryScreen({
  super.key,
  required final DeployTrigger trigger,
  required final ReceivedFeedbackFeed feed,

  /// Called when the count on the Factory tab changes: the deploys ongoing and
  /// waiting.
  final ValueChanged<ETabBadge>? onTabBadgeChanged,

  /// Opens the page of a piece of feedback over this one.
  required final ValueChanged<String> onFeedbackSelected,
  final DateTime Function() clock = _currentTime,
}) extends StatefulWidget {
  static DateTime _currentTime() => system.clock.now();

  @override
  State<FactoryScreen> createState() => _FactoryScreenState();
}

class _FactoryScreenState() extends State<FactoryScreen> {
  /// Narrower than this, the screen is laid out as the phone is.
  static const _narrowestWide = 920.0;

  /// Each report costs the Mac a couple of seconds of work.
  static const _timeBetweenLoads = Duration(seconds: 30);

  /// While a release train runs, it alone is read this often: the report is
  /// too dear for that.
  static const _timeBetweenTrainReads = Duration(seconds: 5);

  FactoryReport? _report;

  /// Read from the home server, apart from the Mac's report.
  List<Campaign>? _campaigns;
  Object? _campaignsError;

  /// Null until the Mac answers.
  IdleCyclesStatus? _idleCycles;

  /// How the feed last had the investigations.
  String? _investigationsSeen;

  /// The last one read.
  FactoryTimelineRecord _timelineRecord = FactoryTimelineRecord.empty;

  /// Also what the release train's own screen redraws from.
  final ValueNotifier<FactoryPipeline?> _pipelineReadings = ValueNotifier(null);

  /// Of [_pipelineReadings], for the release train's own screen.
  final ValueNotifier<TrainBoard?> _trainBoards = ValueNotifier(null);
  Object? _loadError;

  Timer? _trainPoll;
  bool _isTrainScreenOpen = false;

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
    _trainPoll = Timer.periodic(
      _timeBetweenTrainReads,
      (_) => unawaited(_followReleaseTrain()),
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    _trainPoll?.cancel();
    _pipelineReadings.dispose();
    _trainBoards.dispose();
    widget.feed.removeListener(_followFeedback);
    unawaited(_activeDeploy.dispose());
    _pipelinePoll?.cancel();
    super.dispose();
  }

  Future<void> _loadCampaigns() async {
    try {
      final List<Campaign> campaigns = await widget.feed.service
          .fetchCampaigns();
      if (!mounted) return;
      setState(() {
        _campaigns = campaigns;
        _campaignsError = null;
      });
    } catch (error, stackTrace) {
      _log.warn('Could not read campaigns', error, stackTrace);
      if (mounted) setState(() => _campaignsError = error);
    }
  }

  Future<void> _loadIdleCycles() async {
    try {
      final IdleCyclesStatus? idleCycles = await widget.trigger.fetchIdleCycles
          ?.call();
      if (mounted) setState(() => _idleCycles = idleCycles);
    } catch (error, stackTrace) {
      _log.warn('Could not read the idle cycles', error, stackTrace);
      if (mounted) setState(() => _idleCycles = null);
    }
  }

  Future<void> _switchIdleCycles(bool isOn) async {
    try {
      final IdleCyclesStatus switched = await widget.trigger.switchIdleCycles!(
        isOn,
      );
      if (mounted) setState(() => _idleCycles = switched);
    } catch (error, stackTrace) {
      errorBus.add(AppError('Switch improving when idle', error, stackTrace));
    }
  }

  Future<void> _load() async {
    // Not waited for: the Mac may not answer, and these are not its.
    unawaited(_loadCampaigns());
    unawaited(_loadIdleCycles());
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
      // The feedback service is asked for it, so the page does not wait.
      unawaited(_loadTimeline());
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

  Future<void> _loadTimeline() async {
    FactoryTimelineRecord? timelineRecord;
    try {
      timelineRecord = await widget.trigger.fetchFactoryTimeline();
    } catch (error, stackTrace) {
      _log.warn('Could not read the timeline', error, stackTrace);
    }
    if (!mounted) return;
    setState(() {
      _timelineRecord = timelineRecord ?? _timelineRecord;
      _readPipeline();
    });
  }

  Future<void> _followReleaseTrain() async {
    if (_report?.releaseTrain.isUnderWay != true) return;
    // A hidden tab is left to the report; the train's screen covers this one.
    if (!_isTrainScreenOpen && !TickerMode.valuesOf(context).enabled) return;
    final ReleaseTrain releaseTrain;
    try {
      releaseTrain = await widget.trigger.fetchReleaseTrain();
    } catch (error, stackTrace) {
      // The report's next load says so on screen.
      _log.warn('Could not read the release train', error, stackTrace);
      return;
    }
    if (!mounted) return;
    setState(() {
      _report = _report!.withReleaseTrain(releaseTrain);
      _readPipeline();
    });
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
    if (!mounted) return;
    setState(_readPipeline);
    final String seen = [
      for (final feedback in widget.feed.received ?? const [])
        if (feedback.campaignId != null) '${feedback.id} ${feedback.status}',
    ].join();
    if (seen == _investigationsSeen) return;
    _investigationsSeen = seen;
    unawaited(_loadCampaigns());
  }

  void _readPipeline() {
    final FactoryReport? report = _report;
    if (report == null) return;
    _pipelineReadings.value = FactoryPipeline.from(
      timelineRecord: _timelineRecord,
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
    _trainBoards.value = _pipelineReadings.value!.trainBoard;
  }

  void _reportTabBadge() {
    final tabBadge = ETabBadge(
      count: _activeDeploy.jobsInQueue,
      meaning: ETabBadgeMeaning.inProgress,
    );
    if (tabBadge.count == _tabBadge.count) return;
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
      _trainPoll?.cancel();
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

  Future<void> _startCampaign() async {
    final NewCampaign? asked = await NewCampaignDialog.show(
      context,
      apps: {
        for (final ReceivedFeedback feedback in widget.feed.received ?? [])
          feedback.app,
      }.toList()..sort(),
    );
    if (asked == null || !mounted) return;
    try {
      await widget.feed.service.commissionCampaign(
        objective: asked.objective,
        app: asked.app,
        isFactory: asked.isFactory,
        level: asked.level,
      );
      await widget.feed.refresh();
    } catch (error, stackTrace) {
      errorBus.add(AppError('Start campaign', error, stackTrace));
    }
    await _loadCampaigns();
  }

  Widget _campaignsCard({required bool isCompact}) => CampaignsCard(
    campaigns: _campaigns,
    loadError: _campaignsError,
    isCompact: isCompact,
    idleCycles: _idleCycles,
    onIdleCyclesSwitched: (isOn) => unawaited(_switchIdleCycles(isOn)),
    now: widget.clock(),
    onNewSelected: () => unawaited(_startCampaign()),
    // The Feedback screen answers with the campaign's page.
    onSelected: (campaign) => widget.onFeedbackSelected(campaign.itemId),
  );

  void _showDeploysScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeploysScreen(trigger: widget.trigger),
      ),
    );
  }

  Future<void> _showReleaseTrainScreen() async {
    _isTrainScreenOpen = true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReleaseTrainScreen(boards: _trainBoards),
      ),
    );
    _isTrainScreenOpen = false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isCompact = constraints.maxWidth < _narrowestWide;
        return EScaffoldShell(
          contentMaxWidth: 1200,
          appBar: EAppHeader(
            eyebrow: AppIdentity.displayName,
            title: 'Factory',
            actions: [
              if (_report case final report?) ..._controls(report, isCompact),
            ],
          ),
          body: _body(isCompact: isCompact),
        );
      },
    );
  }

  Widget _body({required bool isCompact}) {
    final FactoryReport? report = _report;
    if (report == null) {
      final Widget waitingForMac = _loadError == null
          ? const Center(child: CircularProgressIndicator())
          : ServerLoadFailureView(
              screenName: 'Factory',
              error: _loadError!,
              onRetry: () => unawaited(_load()),
            );
      if (_campaigns?.isNotEmpty != true) return waitingForMac;
      return Column(
        children: [
          _campaignsCard(isCompact: isCompact),
          Expanded(child: waitingForMac),
        ],
      );
    }
    final FactoryPipeline pipeline = _pipelineReadings.value!;
    return EPullToRefresh(
      onRefresh: _reload,
      child: EPageScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._headline(pipeline, report, isCompact: isCompact),
            ELayout.vSpace.md,
            FactoryFloor(
              pipeline: pipeline,
              report: report,
              isCompact: isCompact,
              onDeploysSelected: _showDeploysScreen,
              onFeedbackSelected: widget.onFeedbackSelected,
            ),
            if (pipeline.releaseTrain.isUnderWay) ...[
              ELayout.vSpace.md,
              if (isCompact)
                ReleaseTrainCard(
                  pipeline: pipeline,
                  onSelected: () => unawaited(_showReleaseTrainScreen()),
                )
              else
                ReleaseTrainPanel(pipeline: pipeline),
            ],
            ELayout.vSpace.md,
            _campaignsCard(isCompact: isCompact),
          ],
        ),
      ),
    );
  }

  /// When it will all be resolved and what stops it. What is wrong is told on
  /// the Dashboard.
  List<Widget> _headline(
    FactoryPipeline pipeline,
    FactoryReport report, {
    required bool isCompact,
  }) {
    final TextStyle detailStyle = isCompact
        ? FactoryText.lineSummary
        : FactoryText.summary;
    return [
      Text(
        pipeline.headline,
        style: isCompact ? FactoryText.lineHeadline : FactoryText.headline,
      ),
      for (final holdup in pipeline.holdups)
        Text('${holdup.title}: ${holdup.caption}', style: detailStyle),
      if (report.isPaused)
        Text(
          'Intake is closed: nothing new starts',
          style: detailStyle.copyWith(color: EColors.warning),
        ),
      if (_loadError != null)
        Text(
          'Out of date: the last refresh failed',
          style: detailStyle.copyWith(color: EColors.warning),
        ),
    ];
  }

  /// Closing intake and the emergency stop, side by side in the top bar.
  List<Widget> _controls(FactoryReport report, bool isCompact) {
    final String intake = report.isPaused ? 'closed' : 'open';
    return [
      Text(
        isCompact ? 'Intake' : 'Intake $intake',
        style: FactoryText.control.copyWith(
          color: report.isPaused ? EColors.warning : EColors.success,
        ),
      ),
      Tooltip(
        message: report.isPaused
            ? 'Nothing new starts until you open it.'
            : 'Close it and nothing new starts: no session, test run or '
                  'deploy. Work under way finishes.',
        child: Switch(
          value: !report.isPaused,
          activeTrackColor: EColors.success,
          onChanged: _isActing ? null : (_) => unawaited(_togglePause(report)),
        ),
      ),
      ELayout.hSpace.sm,
      Tooltip(
        message: _whatStopEnds(report),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: EColors.danger,
            backgroundColor: EColors.danger.withValues(alpha: 0.14),
            side: BorderSide(color: EColors.danger.withValues(alpha: 0.5)),
            textStyle: FactoryText.control,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            visualDensity: VisualDensity.compact,
          ),
          onPressed: _isActing ? null : _stopAllWork,
          icon: const Icon(Icons.dangerous, size: 15),
          label: Text(isCompact ? 'Stop all' : 'Emergency stop'),
        ),
      ),
    ];
  }

  String _whatStopEnds(FactoryReport report) {
    final int sessionCount = report.owners
        .where((owner) => owner.isStoppable && owner.id.startsWith('session:'))
        .length;
    final int simulatorCount = report.bootedSimulators.length;
    final List<String> ended = [
      if (sessionCount > 0)
        '$sessionCount ${sessionCount == 1 ? 'session' : 'sessions'}',
      if (report.owners.any((owner) => owner.id == 'jobs'))
        'deploys and local runs',
      if (simulatorCount > 0)
        '$simulatorCount ${simulatorCount == 1 ? 'simulator' : 'simulators'}',
    ];
    return ended.isEmpty
        ? 'Nothing is running to end.'
        : 'Ends ${ended.join(', ')}. Asks first.';
  }

  Future<void> _togglePause(FactoryReport report) => _act(
    report.isPaused ? 'Resume factory' : 'Pause factory',
    report.isPaused
        ? widget.trigger.resumeFactory
        : widget.trigger.pauseFactory,
  );
}
