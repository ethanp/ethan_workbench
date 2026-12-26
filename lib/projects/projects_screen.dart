import 'dart:async';
import 'dart:io';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../commit/commit_all_dialog.dart';
import '../commit/commit_screen.dart';
import '../commit/folder_diff_screen.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/job_screen.dart';
import '../line_age/line_age_analysis.dart';
import '../line_age/line_age_screen.dart';
import '../phone/deploy_http_client.dart';
import '../phone/server_unreachable_notice.dart';
import '../power/mac_power_gauge.dart';
import '../power/mac_power_monitor.dart';
import '../ui/workbench_action_accents.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_controls.dart';
import '../run/local_run_key.dart';
import '../run/local_run_registry.dart';
import '../run/local_run_screen.dart';
import '../run/local_run_state.dart';
import 'active_deploy_watch.dart';
import 'homescreen_layout.dart';
import 'homescreen_side_panel.dart';
import 'homescreen_side_panel_selection.dart';
import 'project_deploy_flow.dart';
import 'project_list_entry.dart';
import 'project_local_run_flow.dart';
import 'project_workbench_row.dart';
import 'workbench_repo_group.dart';
import 'workbench_changes_check_status.dart';
import 'workbench_header_actions.dart';
import 'workbench_project_list.dart';
import 'workbench_column_headers.dart';
import 'workbench_verb_bar.dart';
import 'workbench_verb_columns.dart';
import 'workbench_row_layout.dart';
import 'workbench_row_columns.dart';
import 'workbench_row_source_column.dart';
import 'projects_catalog.dart';
import 'source_repos.dart';
import 'workbench_project.dart';

class const ProjectsScreen({
  required final DeployTrigger trigger,
  final LocalRunRegistry? localRunRegistry,

  /// Starts the Mac power gauge's `powermetrics` process. Widget tests turn it
  /// off so no real process or timer outlives them.
  final bool monitorsMacPower = true,
}) extends StatefulWidget {
  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState() extends State<ProjectsScreen> {
  late final ProjectsCatalog _catalog;
  late final ActiveDeployWatch _activeDeploy;
  late final ProjectDeployFlow _deployFlow;
  late final ProjectLocalRunFlow _localRunFlow;
  late final SourceRepos _sourceRepos = widget.trigger.sourceRepos;
  late final HomescreenSidePanelSelection _sidePanel;
  MacPowerMonitor? _macPowerMonitor;

  /// What a compact list shows.
  var _verb = WorkbenchVerb.deploy;

  Timer? _sourceChangesRefreshTimer;
  // Quick refreshes finish before this fires, so the app bar never flickers.
  static const _refreshBusyRevealDelay = Duration(seconds: 2);
  Timer? _refreshBusyRevealTimer;
  var _refreshBusyRevealed = false;
  static const _changesRecheckInterval = Duration(seconds: 30);
  StreamSubscription<LocalRunState>? _localRunSubscription;
  final _rowChromeByRunKey = <LocalRunKey, LocalRunState>{};

  @override
  void initState() {
    super.initState();
    if (Platform.isMacOS && widget.monitorsMacPower) {
      _macPowerMonitor = MacPowerMonitor();
      unawaited(_macPowerMonitor!.start());
    }
    _sidePanel = HomescreenSidePanelSelection(
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    _catalog = ProjectsCatalog(
      trigger: widget.trigger,
      onCatalogChanged: () {
        if (!mounted) return;
        _syncRefreshBusyReveal();
        setState(() {});
      },
    );
    _activeDeploy = ActiveDeployWatch(
      trigger: widget.trigger,
      onActiveDeployChanged: () {
        if (!mounted) return;
        setState(
          () => _sidePanel.keepJobLogOnOngoingJob(_activeDeploy.ongoing),
        );
      },
      onDeployFinished: _refreshAfterDeployFinished,
    );
    _deployFlow = ProjectDeployFlow(
      trigger: widget.trigger,
      activeDeploy: _activeDeploy,
      showJobInSidePanelOrJobScreen: _showJobInSidePanelOrJobScreen,
    );
    _localRunFlow = ProjectLocalRunFlow(
      showRunInSidePanelOrRunScreen: _showRunInSidePanelOrRunScreen,
    );

    _sourceChangesRefreshTimer = Timer.periodic(_changesRecheckInterval, (_) {
      if (!mounted || _catalog.loading || _catalog.evaluatingChanges) return;
      unawaited(_reload(evaluateChanges: true, analyzeLineAgeAfterLoad: false));
    });

    final localRunRegistry = widget.localRunRegistry;
    if (localRunRegistry != null) {
      _rememberRowChrome(localRunRegistry.knownStates);
      _sidePanel.adoptRestoredActiveRun(localRunRegistry);
      _localRunSubscription = localRunRegistry.stateUpdates.listen((runState) {
        if (!mounted) return;
        if (!_rowChromeChanged(runState)) return;
        setState(() => _sidePanel.adoptRestoredActiveRun(localRunRegistry));
      });
    }

    _activeDeploy.start();
    _sourceRepos.addListener(_redrawSource);
    unawaited(_sourceRepos.loadBeforeProjects());
    unawaited(_reload(evaluateChanges: true));
  }

  @override
  void dispose() {
    _sourceChangesRefreshTimer?.cancel();
    _refreshBusyRevealTimer?.cancel();
    _sourceRepos.removeListener(_redrawSource);
    unawaited(_localRunSubscription?.cancel());
    unawaited(_activeDeploy.dispose());
    _catalog.dispose();
    _macPowerMonitor?.dispose();
    super.dispose();
  }

  void _redrawSource() {
    if (mounted) setState(() {});
  }

  void _syncRefreshBusyReveal() {
    final isBusy = _catalog.loading || _catalog.evaluatingChanges;
    if (!isBusy) {
      _refreshBusyRevealTimer?.cancel();
      _refreshBusyRevealTimer = null;
      _refreshBusyRevealed = false;
      return;
    }
    if (_refreshBusyRevealed || _refreshBusyRevealTimer != null) return;
    _refreshBusyRevealTimer = Timer(_refreshBusyRevealDelay, () {
      _refreshBusyRevealTimer = null;
      if (!mounted) return;
      setState(() => _refreshBusyRevealed = true);
    });
  }

  void _rememberRowChrome(List<LocalRunState> runStates) {
    for (final runState in runStates) {
      final runKey = runState.runKey;
      if (runKey == null) continue;
      _rowChromeByRunKey[runKey] = runState;
    }
  }

  bool _rowChromeChanged(LocalRunState runState) {
    final runKey = runState.runKey;
    if (runKey == null) return false;
    final previous = _rowChromeByRunKey[runKey];
    if (previous != null && previous.sameRowChromeAs(runState)) return false;
    _rowChromeByRunKey[runKey] = runState;
    return true;
  }

  Future<void> _reload({
    required bool evaluateChanges,
    bool analyzeLineAgeAfterLoad = true,
  }) async {
    final outcome = await _catalog.load(evaluateChanges: evaluateChanges);
    if (!mounted) return;
    if (outcome == ProjectsCatalogLoadOutcome.unauthorized) {
      await widget.trigger.onUnauthorized?.call();
      return;
    }
    if (outcome == ProjectsCatalogLoadOutcome.failed &&
        evaluateChanges &&
        _catalog.hasProjects &&
        _catalog.loadError is! ServerUnreachableException) {
      final message = _catalog.lastFailureMessage;
      if (message != null) {
        context.textSnackBar(message);
      }
    }
    setState(() {});
    unawaited(_sourceRepos.refreshCounts(_catalog.projects));
    if (analyzeLineAgeAfterLoad &&
        outcome == ProjectsCatalogLoadOutcome.succeeded) {
      unawaited(_sourceRepos.measureLineAge(_catalog.projects));
    }
  }

  Future<void> _afterJobScreenClosed() async {
    await _activeDeploy.refresh();
    await _reload(evaluateChanges: true);
  }

  void _refreshAfterDeployFinished(DeployJob job) {
    if (!mounted) return;
    if (job.status != DeployJobStatus.succeeded) return;
    _catalog.markPlatformCurrentAfterDeploy(job);
    unawaited(_reload(evaluateChanges: true));
  }

  void _showJobInSidePanelOrJobScreen(DeployJob job) {
    if (!mounted) return;
    if (!_sidePanelFits(HomescreenSidePanelSelection.jobWidths)) {
      unawaited(_pushJobScreen(job));
      return;
    }
    _sidePanel.showJob(job);
  }

  /// A job's log or a run fits in the side panel beside the list.
  bool _sidePanelFits(BoxConstraints widths) =>
      !EWidthClass.of(context).isCompact &&
      _homescreenLayout(
        _rowColumns(_listEntries),
        availableWidth: context.size!.width,
        detailOpen: true,
        sidePanelWidths: widths,
      ).showsSidePanel;

  Future<void> _pushJobScreen(DeployJob job) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            JobScreen(trigger: widget.trigger, initialJob: job),
      ),
    );
    await _afterJobScreenClosed();
  }

  void _closeInlineJob() {
    _sidePanel.closeJob();
    unawaited(_afterJobScreenClosed());
  }

  void _showRunInSidePanelOrRunScreen(LocalRunControls controls) {
    if (!mounted) return;
    if (!_sidePanelFits(HomescreenSidePanelSelection.runWidths)) {
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (context) => LocalRunScreen(session: controls),
          ),
        ),
      );
      return;
    }
    _sidePanel.showRun(controls, ongoingDeploy: _activeDeploy.ongoing);
  }

  void _selectRunInPane(LocalRunKey runKey) {
    final registry = widget.localRunRegistry;
    if (registry == null) return;
    _showRunInSidePanelOrRunScreen(registry.controlsFor(runKey));
  }

  Future<void> _showOngoingJobScreen() async {
    final job = _activeDeploy.ongoing;
    if (job == null) return;
    await _deployFlow.showJobScreen(
      context,
      job,
      afterJobScreenClosed: _afterJobScreenClosed,
    );
  }

  Future<void> _deploy(WorkbenchProject project, DeployPlatform platform) {
    return _deployFlow.startDeploy(
      context,
      project: project,
      platform: platform,
      afterJobScreenClosed: _afterJobScreenClosed,
    );
  }

  Future<void> _run(WorkbenchProject project, FlutterRunDevice device) async {
    final registry = widget.localRunRegistry;
    if (registry == null) return;
    await _localRunFlow.startOrShowLocalRun(
      context,
      registry: registry,
      project: project,
      device: device,
    );
  }

  Future<void> _stopRun(
    WorkbenchProject project,
    FlutterRunDevice device,
  ) async {
    final registry = widget.localRunRegistry;
    if (registry == null) return;
    await _localRunFlow.stop(
      context,
      registry: registry,
      project: project,
      device: device,
    );
  }

  void _showLineAgeScreen(LineAgeAnalysis analysis) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => LineAgeScreen(analysis: analysis),
      ),
    );
  }

  List<WorkbenchListAction> get _listActions => [
    _deployChangedAction,
    _commitAllAction,
    _flutterLineAgeAction,
  ];

  WorkbenchListAction get _deployChangedAction {
    var changedCount = 0;
    for (final project in _catalog.projects) {
      changedCount += project.changedPlatforms.length;
    }
    return WorkbenchListAction(
      icon: Icons.rocket_launch_rounded,
      title: 'Deploy',
      detail: changedCount == 0 ? 'none changed' : '$changedCount changed',
      buttonLabel: switch (changedCount) {
        0 => 'Nothing changed to deploy',
        1 => 'Deploy 1 changed',
        _ => 'Deploy all $changedCount changed',
      },
      accent: EColors.accentGlow,
      onActivated: changedCount == 0
          ? null
          : () => unawaited(
              _deployFlow.startChangedDeploys(
                context,
                projects: _catalog.projects,
                afterJobScreenClosed: _afterJobScreenClosed,
              ),
            ),
    );
  }

  WorkbenchListAction get _commitAllAction {
    final List<String> changedRepos = _sourceRepos.changedReposAmong(
      _catalog.projects,
    );
    final String detail = switch (changedRepos.length) {
      0 => _everyRepoCounted ? 'all clean' : '…',
      1 => '1 repo',
      final int repoCount => '$repoCount repos',
    };
    return WorkbenchListAction(
      icon: Icons.auto_awesome_rounded,
      title: 'Commit all',
      detail: detail,
      buttonLabel: 'Commit all · $detail',
      accent: WorkbenchActionAccents.commit,
      onActivated: changedRepos.isEmpty
          ? null
          : () => unawaited(_showCommitAllDialog(changedRepos)),
    );
  }

  /// False until the first count, and on a phone that never reached the Mac:
  /// no changed repo is then no news, not a clean fleet.
  bool get _everyRepoCounted {
    final Set<String> gitRoots = _catalog.projects
        .map((project) => _sourceRepos.gitRootOf(project.path))
        .nonNulls
        .toSet();
    return gitRoots.isNotEmpty &&
        gitRoots.every((gitRoot) => _sourceRepos.repoCounts(gitRoot) != null);
  }

  Future<void> _showCommitAllDialog(List<String> changedRepos) async {
    await CommitAllDialog.show(
      context,
      workingTrees: changedRepos.mapL(_sourceRepos.workingTreeOf),
    );
    await _sourceRepos.refreshCounts(_catalog.projects);
  }

  WorkbenchListAction get _flutterLineAgeAction => WorkbenchListAction(
    icon: Icons.bar_chart_rounded,
    title: 'Line age',
    detail: _sourceRepos.fleetLineAgeSubtitle,
    buttonLabel: 'Line age · ${_sourceRepos.fleetLineAgeSubtitle}',
    accent: WorkbenchActionAccents.lineAge,
    onActivated: () => _showLineAgeScreen(_sourceRepos.fleetLineAge()),
  );

  Future<void> _showCommitScreen(String gitRoot) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            CommitScreen(workingTree: _sourceRepos.workingTreeOf(gitRoot)),
      ),
    );
    await _refreshRepoCounts(gitRoot);
  }

  Future<void> _showFolderDiffScreen(
    WorkbenchProject project, {
    required String gitRoot,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            FolderDiffScreen(folderDiff: _sourceRepos.folderDiffOf(project)),
      ),
    );
    await _refreshRepoCounts(gitRoot);
  }

  Future<void> _refreshRepoCounts(String gitRoot) => _sourceRepos.refreshCounts(
    _catalog.projects.whereL(
      (project) => _sourceRepos.gitRootOf(project.path) == gitRoot,
    ),
  );

  Future<void> _signOut() async {
    await widget.trigger.onSignOut?.call();
  }

  @override
  Widget build(BuildContext context) {
    final bool compact = EWidthClass.of(context).isCompact;
    return EScaffoldShell(
      // The homescreen layout sizes the list; the shell must not.
      contentMaxWidth: double.infinity,
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: widget.trigger.title,
        actions: [
          if (_catalog.hasProjects && !compact)
            WorkbenchHeaderActions(actions: _listActions),
          if (_macPowerMonitor != null)
            MacPowerGauge(monitor: _macPowerMonitor!),
          if (widget.trigger.showSignOut)
            IconButton(
              tooltip: 'Sign out',
              onPressed: () => unawaited(_signOut()),
              icon: const Icon(Icons.logout_rounded),
            ),
        ],
      ),
      body: compact ? _oneVerbAtATime() : _tableBesidePanel(),
    );
  }

  Widget _tableBesidePanel() => LayoutBuilder(
    builder: (context, constraints) =>
        _projectListWithPanel(_listEntries, constraints.maxWidth),
  );

  Widget _oneVerbAtATime() {
    final List<WorkbenchVerb> verbs = [
      WorkbenchVerb.deploy,
      if (widget.localRunRegistry != null) WorkbenchVerb.run,
      WorkbenchVerb.source,
    ];
    final List<ProjectListEntry> entries = _verb == WorkbenchVerb.source
        ? _listEntries
        : ProjectListEntry.installableOn(
            _listEntries,
            widget.trigger.preferredPlatforms,
          );
    return Column(
      children: [
        if (_catalog.hasProjects)
          WorkbenchVerbBar(
            verbs: verbs,
            selected: _verb,
            onSelected: (verb) => setState(() => _verb = verb),
            actions: switch (_verb) {
              WorkbenchVerb.deploy => [_deployChangedAction],
              WorkbenchVerb.run => const [],
              WorkbenchVerb.source => [_commitAllAction, _flutterLineAgeAction],
            },
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = WorkbenchVerbColumns.of(
                verb: _verb,
                platforms: widget.trigger.preferredPlatforms,
                rowWidth:
                    constraints.maxWidth -
                    WorkbenchRowLayout.listChromeWidth(compact: true),
                textScaler: MediaQuery.textScalerOf(context),
              );
              return WorkbenchVerbColumnsScope(
                columns: columns,
                child: _body(entries, columnHeaders: columns.headers()),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _projectListWithPanel(
    List<ProjectListEntry> entries,
    double availableWidth,
  ) {
    final HomescreenLayout layout = _homescreenLayout(
      _rowColumns(entries),
      availableWidth: availableWidth,
      sidePanelWidths: _sidePanel.widths(
        hasQueuePanelContent: _activeDeploy.hasQueuePanelContent,
      ),
      detailOpen: _sidePanel.detailOpen,
    );
    final list = SizedBox(
      width: layout.listContentWidth,
      child: WorkbenchRowLayoutScope(
        layout: layout.rows,
        child: _body(entries, columnHeaders: const WorkbenchColumnHeaders()),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: layout.listWidth,
          child: layout.listContentWidth > layout.listWidth
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: list,
                )
              : list,
        ),
        if (layout.showsSidePanel)
          HomescreenSidePanel(
            width: layout.sidePanelWidth,
            selection: _sidePanel,
            activeDeploy: _activeDeploy,
            trigger: widget.trigger,
            localRunRegistry: widget.localRunRegistry,
            onShowJob: _showJobInSidePanelOrJobScreen,
            onCloseJob: _closeInlineJob,
            onOpenOngoingDeploy: () => unawaited(_showOngoingJobScreen()),
            onRunSelected: _selectRunInPane,
          ),
        const Spacer(),
      ],
    );
  }

  HomescreenLayout _homescreenLayout(
    WorkbenchRowColumns columns, {
    required double availableWidth,
    required BoxConstraints sidePanelWidths,
    required bool detailOpen,
  }) {
    return HomescreenLayout.of(
      screenWidth: availableWidth,
      columns: columns,
      textScaler: MediaQuery.textScalerOf(context),
      detailOpen: detailOpen,
      sidePanelWidths: sidePanelWidths,
    );
  }

  Widget _body(
    List<ProjectListEntry> entries, {
    required Widget columnHeaders,
  }) {
    if (_catalog.loading && !_catalog.hasProjects) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_catalog.loadError != null && !_catalog.hasProjects) {
      return _projectsLoadFailure();
    }
    final Object? failure = _catalog.loadError;
    final list = WorkbenchProjectList(
      columnHeaders: columnHeaders,
      changesCheck: WorkbenchChangesCheckStatus(
        changesProgress: _catalog.changesProgress,
        checkingShown: _catalog.evaluatingChanges && _refreshBusyRevealed,
        busy: _catalog.loading || _catalog.evaluatingChanges,
        lastCheckedAt: _catalog.lastChangesCheckedAt,
        recheckInterval: _changesRecheckInterval,
        onCheckNow: () => unawaited(_reload(evaluateChanges: true)),
      ),
      entryCount: entries.length,
      entryBuilder: (index) => switch (entries[index]) {
        SingleProjectEntry(:final project) => _projectRow(
          project,
          source: _repoSource(_sourceRepos.gitRootOf(project.path)),
        ),
        final RepoGroupEntry repoGroup => _repoGroup(repoGroup),
      },
      onRefresh: () => _reload(evaluateChanges: true),
    );
    if (failure is! ServerUnreachableException) return list;
    return Column(
      children: [
        _unreachableAboveList(failure),
        Expanded(child: list),
      ],
    );
  }

  /// The listed projects are from before the Mac stopped answering, so the
  /// explanation stays above them until a load succeeds.
  Widget _unreachableAboveList(ServerUnreachableException unreachable) {
    final double listPadH = WorkbenchRowLayout.listPadH(
      compact: EWidthClass.of(context).isCompact,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(listPadH, ELayout.spaceSm, listPadH, 0),
      child: ServerUnreachableNotice(
        unreachable: unreachable,
        onRetry: () => unawaited(_reload(evaluateChanges: true)),
      ),
    );
  }

  List<ProjectListEntry> get _listEntries => ProjectListEntry.alphabetical(
    _catalog.projects,
    gitRootOf: _sourceRepos.gitRootOf,
  );

  Widget _repoGroup(RepoGroupEntry repoGroup) {
    return WorkbenchRepoGroup(
      key: ValueKey(repoGroup.gitRoot),
      repoGroup: repoGroup,
      repoSource: _repoSource(repoGroup.gitRoot),
      appRow: (project, guide) => _projectRow(
        project,
        repoGroupGuide: guide,
        source: WorkbenchRowSourceColumn(
          changesScope: WorkbenchSourceChangesScope.appFolder,
          changes: _sourceRepos.folderCounts(project),
          onChangesSelected: () => unawaited(
            _showFolderDiffScreen(project, gitRoot: repoGroup.gitRoot),
          ),
          lineAgeSubtitle: null,
        ),
      ),
    );
  }

  /// Commit and Line age for the whole repo; blank for a project in none.
  WorkbenchRowSourceColumn _repoSource(String? gitRoot) {
    if (gitRoot == null) {
      return const WorkbenchRowSourceColumn(
        changesScope: null,
        changes: null,
        lineAgeSubtitle: null,
      );
    }
    return WorkbenchRowSourceColumn(
      changesScope: WorkbenchSourceChangesScope.repo,
      changes: _sourceRepos.repoCounts(gitRoot),
      onChangesSelected: () => unawaited(_showCommitScreen(gitRoot)),
      lineAgeSubtitle: _sourceRepos.lineAgeSubtitle(gitRoot),
      onLineAge: () => _showLineAgeScreen(_sourceRepos.lineAgeOf(gitRoot)),
    );
  }

  WorkbenchRowColumns _rowColumns(List<ProjectListEntry> entries) =>
      WorkbenchRowColumns(
        platforms: widget.trigger.preferredPlatforms,
        canRunLocally: widget.localRunRegistry != null,
        entries: entries,
      );

  Widget _projectsLoadFailure() {
    return ServerLoadFailureView(
      screenName: 'Projects',
      error: _catalog.loadError!,
      onRetry: () => unawaited(_reload(evaluateChanges: false)),
    );
  }

  Widget _projectRow(
    WorkbenchProject project, {
    required WorkbenchRowSourceColumn source,
    WorkbenchRepoGroupGuide? repoGroupGuide,
  }) {
    return ProjectWorkbenchRow(
      key: ValueKey(project.projectId),
      project: project,
      platforms: widget.trigger.preferredPlatforms,
      repoGroupGuide: repoGroupGuide,
      runStateFor: (device) {
        final registry = widget.localRunRegistry;
        if (registry == null) return LocalRunState.idle;
        return registry.stateFor(
          LocalRunKey(projectId: project.projectId, deviceKey: device.key),
        );
      },
      source: source,
      ongoingDeploy: _activeDeploy.forProject(project.projectId),
      ongoingDeployRemaining: () => _activeDeploy.ongoingRemainingEstimate,
      waitingDeploys: _activeDeploy.waiting,
      onDeploy: (platform) => unawaited(_deploy(project, platform)),
      onRun: (device) => unawaited(_run(project, device)),
      onStopRun: (device) => unawaited(_stopRun(project, device)),
      onOpenOngoingDeploy: () => unawaited(_showOngoingJobScreen()),
    );
  }
}
