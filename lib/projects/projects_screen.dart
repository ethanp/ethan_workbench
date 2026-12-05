import 'dart:async';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

import '../app_identity.dart';
import '../commit/commit_screen.dart';
import '../commit/folder_diff_screen.dart';
import '../commit/uncommitted_changes_cache.dart';
import '../deploy/deploy_job.dart';
import '../ui/workbench_domain_appearance.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/job_screen.dart';
import '../line_age/line_age_analyzer.dart';
import '../line_age/line_age_cache.dart';
import '../line_age/line_age_screen.dart';
import '../line_age/flutter_line_age.dart';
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
import 'homescreen_rail_selection.dart';
import 'homescreen_source_cache.dart';
import 'project_deploy_flow.dart';
import 'project_list_entry.dart';
import 'project_local_run_flow.dart';
import 'project_workbench_row.dart';
import 'workbench_column_headers.dart';
import 'workbench_repo_group.dart';
import 'workbench_row_layout.dart';
import 'workbench_row_source_column.dart';
import 'projects_catalog.dart';
import 'source_changes_progress.dart';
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
  late final HomescreenSourceCache _sourceCache;
  late final HomescreenRailSelection _rails;
  MacPowerMonitor? _macPowerMonitor;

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
    _sourceCache = HomescreenSourceCache(
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    _rails = HomescreenRailSelection(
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
        setState(() => _rails.keepBuildLogOnNowJob(_activeDeploy.ongoing));
      },
      onDeployFinished: _refreshAfterDeployFinished,
    );
    _deployFlow = ProjectDeployFlow(
      trigger: widget.trigger,
      activeDeploy: _activeDeploy,
      showJobInSideRailOrJobScreen: _showJobInSideRailOrJobScreen,
    );
    _localRunFlow = ProjectLocalRunFlow(
      showRunInSideRailOrRunScreen: _showRunInSideRailOrRunScreen,
    );

    _sourceChangesRefreshTimer = Timer.periodic(_changesRecheckInterval, (_) {
      if (!mounted || _catalog.loading || _catalog.evaluatingChanges) return;
      unawaited(_reload(evaluateChanges: true, analyzeLineAgeAfterLoad: false));
    });

    final localRunRegistry = widget.localRunRegistry;
    if (localRunRegistry != null) {
      _rememberRowChrome(localRunRegistry.knownStates);
      _rails.adoptRestoredActiveRunInRail(localRunRegistry);
      _localRunSubscription = localRunRegistry.stateUpdates.listen((runState) {
        if (!mounted) return;
        if (!_rowChromeChanged(runState)) return;
        setState(() => _rails.adoptRestoredActiveRunInRail(localRunRegistry));
      });
    }

    _activeDeploy.start();
    _sourceCache.listenToUncommittedChanges();
    unawaited(_sourceCache.loadPersistedLineAge());
    unawaited(_reload(evaluateChanges: true));
  }

  @override
  void dispose() {
    _sourceChangesRefreshTimer?.cancel();
    _refreshBusyRevealTimer?.cancel();
    _sourceCache.stopListeningToUncommittedChanges();
    unawaited(_localRunSubscription?.cancel());
    unawaited(_activeDeploy.dispose());
    _catalog.dispose();
    _macPowerMonitor?.dispose();
    super.dispose();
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
        _catalog.hasProjects) {
      final message = _catalog.lastFailureMessage;
      if (message != null) {
        context.textSnackBar(message);
      }
    }
    setState(() {});
    if (widget.trigger.showLineAgeAnalysis) {
      unawaited(
        _sourceCache.refreshUncommitted(
          _catalog.projects.map((project) => project.path),
        ),
      );
    }
    if (analyzeLineAgeAfterLoad &&
        outcome == ProjectsCatalogLoadOutcome.succeeded &&
        widget.trigger.showLineAgeAnalysis) {
      unawaited(
        _sourceCache.blameDistinctGitRoots(
          flutterRoots: widget.trigger.flutterRoots,
        ),
      );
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

  void _showJobInSideRailOrJobScreen(DeployJob job) {
    if (!mounted) return;
    if (EWidthClass.of(context).isCompact) {
      unawaited(_pushJobScreen(job));
      return;
    }
    _rails.showJobInSideRail(job);
  }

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
    _rails.closeInlineJob();
    unawaited(_afterJobScreenClosed());
  }

  void _showRunInSideRailOrRunScreen(LocalRunControls controls) {
    if (!mounted) return;
    if (EWidthClass.of(context).isCompact) {
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (context) => LocalRunScreen(session: controls),
          ),
        ),
      );
      return;
    }
    _rails.showRunInSideRail(controls, ongoingDeploy: _activeDeploy.ongoing);
  }

  void _selectRunInPane(LocalRunKey runKey) {
    final registry = widget.localRunRegistry;
    if (registry == null) return;
    _showRunInSideRailOrRunScreen(registry.controlsFor(runKey));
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

  void _showFlutterLineAgeScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => LineAgeScreen.flutterFleet(
          flutterRoots: widget.trigger.flutterRoots,
        ),
      ),
    );
  }

  WorkbenchColumnHeaderAction get _deployChangedAction {
    var changedCount = 0;
    for (final project in _catalog.projects) {
      changedCount += project.changedPlatforms.length;
    }
    return WorkbenchColumnHeaderAction(
      icon: Icons.rocket_launch_rounded,
      title: 'Deploy',
      detail: changedCount == 0 ? 'none changed' : '$changedCount changed',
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

  WorkbenchColumnHeaderAction get _flutterLineAgeAction =>
      WorkbenchColumnHeaderAction(
        icon: Icons.bar_chart_rounded,
        title: 'Line age',
        detail: FlutterLineAge(flutterRoots: widget.trigger.flutterRoots)
            .cachedSlocSubtitle(),
        accent: WorkbenchActionAccents.lineAge,
        onActivated: _showFlutterLineAgeScreen,
      );

  void _showLineAgeScreen(String folderPath) {
    final gitRoot = LineAgeAnalyzer.findGitRoot(folderPath) ?? folderPath;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => LineAgeScreen.repo(
          repoPath: gitRoot,
          repoName: path.basename(gitRoot),
        ),
      ),
    );
  }

  Future<void> _showCommitScreen(String folderPath) async {
    final gitRoot = LineAgeAnalyzer.findGitRoot(folderPath) ?? folderPath;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            CommitScreen(gitRoot: gitRoot, repoName: path.basename(gitRoot)),
      ),
    );
    await UncommittedChangesCache.instance.refreshRepoOf(gitRoot);
  }

  Future<void> _showFolderDiffScreen(
    WorkbenchProject project, {
    required String gitRoot,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => FolderDiffScreen(
          gitRoot: gitRoot,
          folderPath: project.path,
          appName: project.name,
        ),
      ),
    );
    await UncommittedChangesCache.instance.refreshRepoOf(gitRoot);
  }

  Future<void> _signOut() async {
    await widget.trigger.onSignOut?.call();
  }

  @override
  Widget build(BuildContext context) {
    final compact = EWidthClass.of(context).isCompact;
    final showSideRail = _rails.showSideRail(
      compact: compact,
      hasQueuePanelContent: _activeDeploy.hasQueuePanelContent,
    );

    return EScaffoldShell(
      contentMaxWidth: showSideRail ? double.infinity : ELayout.contentMaxWidth,
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: widget.trigger.title,
        actions: [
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
      body: showSideRail ? _bodyWithSideRail(compact: compact) : _body(),
    );
  }

  Widget _runPane(double width) {
    final LocalRunControls inlineRun = _rails.inlineRun!;
    if (_rails.runRailCollapsed) {
      return HomescreenCollapsedRail(
        title: 'Run',
        statusColor: inlineRun.state.status.chipTone.foreground,
        onExpand: _rails.expandRunRail,
      );
    }
    return HomescreenRunPane(
      width: width,
      inlineRun: inlineRun,
      sessions: _rails.runPaneSessions(widget.localRunRegistry),
      onSessionSelected: _selectRunInPane,
      onDismiss: _rails.closeInlineRun,
      onCollapse: _rails.collapseRunRail,
    );
  }

  Widget _deployPane(double width) {
    if (_rails.deployRailCollapsed) {
      final DeployJob? ongoing = _activeDeploy.ongoing;
      return HomescreenCollapsedRail(
        title: _rails.inlineJob == null ? 'Queue' : 'Deploy',
        statusColor: ongoing == null
            ? EColors.textMuted
            : ongoing.status.statusTone.foreground,
        count: (ongoing == null ? 0 : 1) + _activeDeploy.waiting.length,
        onExpand: _rails.expandDeployRail,
      );
    }
    return HomescreenDeployPane(
      width: width,
      activeDeploy: _activeDeploy,
      trigger: widget.trigger,
      inlineJob: _rails.inlineJob,
      onShowJob: _showJobInSideRailOrJobScreen,
      onDismiss: _closeInlineJob,
      onOpenOngoing: () => unawaited(_showOngoingJobScreen()),
      onCollapse: _rails.collapseDeployRail,
    );
  }

  Widget _bodyWithSideRail({required bool compact}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final paneWidths = _rails.paneWidths(
          totalWidth: constraints.maxWidth,
          compact: compact,
          rowColumns: _rowColumns,
          hasQueuePanelContent: _activeDeploy.hasQueuePanelContent,
        );
        return HomescreenSideRails(
          list: _body(),
          paneWidths: paneWidths,
          deployPane: paneWidths.deploy > 0
              ? _deployPane(paneWidths.deploy)
              : null,
          runPane: paneWidths.run > 0 ? _runPane(paneWidths.run) : null,
        );
      },
    );
  }

  /// When changed status was last checked and how often it rechecks on its
  /// own; a click checks now.
  /// How often changed status rechecks on its own, then when it last did
  /// (dropped whole when the column is too narrow); a click checks now.
  Widget _changesCheckedCaption() {
    return ValueListenableBuilder<SourceChangesProgress?>(
      valueListenable: _catalog.changesProgress,
      builder: (context, progress, _) {
        final bool checkingShown =
            _catalog.evaluatingChanges && _refreshBusyRevealed;
        final bool isBusy = _catalog.loading || _catalog.evaluatingChanges;
        final String recheckInterval =
            'rechecks every ${_changesRecheckInterval.formattedSeconds}';
        final DateTime? lastCheckedAt = _catalog.lastChangesCheckedAt;
        final String? checkedAgo = lastCheckedAt == null
            ? null
            : 'checked ${lastCheckedAt.relativeTimeAgo()}';
        return Tooltip(
          message: [
            'Changed status $recheckInterval',
            ?checkedAgo,
            'click to check now',
          ].join(' · '),
          child: InkWell(
            onTap: isBusy
                ? null
                : () => unawaited(_reload(evaluateChanges: true)),
            borderRadius: ELayout.borderRadiusPill,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: LayoutBuilder(
                builder: (context, constraints) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (checkingShown) ...[
                      SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          value: progress?.fraction,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        _longestCaptionThatFits(
                          context,
                          width:
                              constraints.maxWidth - (checkingShown ? 14 : 0),
                          captions: checkingShown
                              ? [?progress?.caption, 'checking']
                              : [
                                  if (checkedAgo != null)
                                    '$recheckInterval · $checkedAgo',
                                  recheckInterval,
                                ],
                        ),
                        style: _changesCheckedCaptionStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static TextStyle get _changesCheckedCaptionStyle => EText.caption.copyWith(
    color: EColors.textMuted,
    fontSize: ELayout.typeSize(10.5),
    height: 1.1,
  );

  /// The first of [captions] (longest first) that fits [width]; none at all
  /// when even the shortest would truncate.
  String _longestCaptionThatFits(
    BuildContext context, {
    required double width,
    required List<String> captions,
  }) {
    for (final caption in captions) {
      if (caption.laidOutWidthIn(context, _changesCheckedCaptionStyle) <=
          width) {
        return caption;
      }
    }
    return '';
  }

  Widget _body() {
    if (_catalog.loading && !_catalog.hasProjects) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_catalog.errorMessage != null && !_catalog.hasProjects) {
      return _emptyState();
    }

    final compact = EWidthClass.of(context).isCompact;
    final listPadH = compact ? 6.0 : ELayout.spaceXl;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            listPadH,
            ELayout.spaceMd,
            listPadH,
            ELayout.spaceSm,
          ),
          child: WorkbenchColumnHeaders(
            columns: _rowColumns,
            deployAction: _deployChangedAction,
            deployChangesCheckedCaption: _changesCheckedCaption(),
            sourceAction: widget.trigger.showLineAgeAnalysis
                ? _flutterLineAgeAction
                : null,
          ),
        ),
        Expanded(child: _projectList(listPadH: listPadH)),
      ],
    );
  }

  Widget _projectList({required double listPadH}) {
    // Repo groups need this Mac's checkouts; the phone lists projects flat.
    final List<ProjectListEntry> entries = widget.trigger.showLineAgeAnalysis
        ? ProjectListEntry.groupedByRepo(
            _catalog.projects,
            gitRootOf: LineAgeAnalyzer.findGitRoot,
          )
        : _catalog.projects.mapL(SingleProjectEntry.new);
    return RefreshIndicator(
      color: EColors.accentGlow,
      backgroundColor: EColors.surface,
      onRefresh: () => _reload(evaluateChanges: true),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          listPadH,
          0,
          listPadH,
          ELayout.spaceXl + 8,
        ),
        itemCount: entries.length,
        separatorBuilder: (context, index) => ELayout.vSpace.md,
        itemBuilder: (context, index) => switch (entries[index]) {
          SingleProjectEntry(:final project) => _projectRow(
            project,
            source: _repoSource(project.path),
          ),
          final RepoGroupEntry repoGroup => _repoGroup(repoGroup),
        },
      ),
    );
  }

  Widget _repoGroup(RepoGroupEntry repoGroup) {
    return WorkbenchRepoGroup(
      key: ValueKey(repoGroup.gitRoot),
      columns: _rowColumns,
      repoName: repoGroup.repoName,
      repoSource: _repoSource(repoGroup.gitRoot),
      appRows: [
        for (final (int appIndex, WorkbenchProject project)
            in repoGroup.projects.indexed)
          _projectRow(
            project,
            borderRadius: WorkbenchRepoGroup.appRowRadius(
              appIndex,
              appCount: repoGroup.projects.length,
            ),
            source: WorkbenchRowFolderDiffColumn(
              folderChanges: UncommittedChangesCache.instance.countsForFolder(
                project.path,
              ),
              onShowFolderDiff: () => unawaited(
                _showFolderDiffScreen(project, gitRoot: repoGroup.gitRoot),
              ),
            ),
          ),
      ],
    );
  }

  /// Line age and Commit for the whole repo holding [folderPath].
  Widget _repoSource(String folderPath) {
    return WorkbenchRowSourceColumn(
      showLineAge: _rowColumns.showSource,
      lineAgeSubtitle: LineAgeCache.instance.slocSubtitleForRepoPath(
        folderPath,
      ),
      onLineAge: () => _showLineAgeScreen(folderPath),
      showCommit:
          widget.trigger.showLineAgeAnalysis &&
          LineAgeAnalyzer.findGitRoot(folderPath) != null,
      uncommittedChanges: UncommittedChangesCache.instance.countsForRepoOf(
        folderPath,
      ),
      onCommit: () => unawaited(_showCommitScreen(folderPath)),
    );
  }

  WorkbenchRowColumns get _rowColumns => WorkbenchRowColumns(
    platforms: widget.trigger.preferredPlatforms,
    canRunLocally: widget.localRunRegistry != null,
    showSource: widget.trigger.showLineAgeAnalysis,
  );

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 48,
              color: EColors.textMuted,
            ),
            const SizedBox(height: 18),
            Text(
              'No projects available',
              style: EText.section,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            SelectableText(
              _catalog.errorMessage!,
              style: EText.body.medium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: () => unawaited(_reload(evaluateChanges: false)),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _projectRow(
    WorkbenchProject project, {
    required Widget source,
    BorderRadius? borderRadius,
  }) {
    return ProjectWorkbenchRow(
      key: ValueKey(project.projectId),
      project: project,
      columns: _rowColumns,
      platforms: _catalog.platformsFor(project),
      borderRadius: borderRadius,
      runStateFor: (device) {
        final registry = widget.localRunRegistry;
        if (registry == null) return LocalRunState.idle;
        return registry.stateFor(
          LocalRunKey(projectId: project.projectId, deviceKey: device.key),
        );
      },
      source: source,
      ongoingDeploy: _activeDeploy.forProject(project.projectId),
      waitingDeploys: _activeDeploy.waiting,
      onDeploy: (platform) => unawaited(_deploy(project, platform)),
      onRun: (device) => unawaited(_run(project, device)),
      onStopRun: (device) => unawaited(_stopRun(project, device)),
      onOpenOngoingDeploy: () => unawaited(_showOngoingJobScreen()),
    );
  }
}
