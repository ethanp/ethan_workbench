import 'dart:async';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../projects/active_deploy_watch.dart';
import 'deploy.dart';
import '../projects/workbench_project.dart';
import 'deploy_batch.dart';
import 'deploy_batch_detail.dart';
import 'deploy_batch_list.dart';
import 'deploy_errors.dart';
import 'deploy_failure.dart';
import 'deploy_job.dart';
import 'deploy_queue_section.dart';
import 'deploy_run_record.dart';
import 'deploy_trigger.dart';
import 'job_screen.dart';
import 'loaded_deploy_history.dart';
import '../phone/deploy_http_client.dart';
import '../phone/server_unreachable_notice.dart';

/// What is deploying, and did the last deploys succeed? The deploy queue while
/// there is one, then the latest batch in full, then earlier ones in a line
/// each. A wide window has the queue and the batches on the left, and the
/// selected batch or a deploy's log on the right.
class const DeploysScreen({
  super.key,
  required final DeployTrigger trigger,

  /// Only this project's past deploys; null for every project's.
  final WorkbenchProject? project,
}) extends StatefulWidget {
  @override
  State<DeploysScreen> createState() => _DeploysScreenState();
}

class _DeploysScreenState() extends State<DeploysScreen> {
  LoadedDeployHistory _history = LoadedDeployHistory.none;
  List<DeployBatch> _batches = const [];
  late final ActiveDeployWatch _activeDeploy;

  /// Null follows the latest batch.
  String? _selectedBatchId;
  String? _startingAgainRunId;
  Map<String, Uint8List> _iconsByProjectId = const {};
  bool _loading = true;
  Object? _loadError;
  bool _loadingOlder = false;

  /// Stops loading on scroll until the person tries again.
  bool _olderFailed = false;
  StreamSubscription<DeployJob>? _jobUpdatesSubscription;
  Timer? _historyPoll;

  /// Run whose log covers the batch in a wide window. A narrow window pushes
  /// the full-screen [JobScreen] instead.
  DeployJob? _selectedRunJob;

  @override
  void initState() {
    super.initState();
    _activeDeploy = ActiveDeployWatch(
      trigger: widget.trigger,
      onActiveDeployChanged: () {
        if (!mounted) return;
        setState(() {});
      },
    )..start();
    final jobUpdates = widget.trigger.jobUpdates;
    if (jobUpdates != null) {
      _jobUpdatesSubscription = jobUpdates.listen((_) {
        unawaited(_loadHistory(showSpinner: false));
      });
    }
    // Always poll: first paint often races ledger attach / PowerSync download.
    _historyPoll = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_loadHistory(showSpinner: false)),
    );
    unawaited(_loadHistory());
  }

  @override
  void dispose() {
    unawaited(_activeDeploy.dispose());
    _historyPoll?.cancel();
    unawaited(_jobUpdatesSubscription?.cancel());
    super.dispose();
  }

  Future<void> _loadHistory({bool showSpinner = true}) async {
    if (showSpinner) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final runs = await widget.trigger.listDeployHistory();
      final iconsByProjectId = showSpinner || _iconsByProjectId.isEmpty
          ? await _loadIconsByProjectId()
          : _iconsByProjectId;
      if (!mounted) return;
      setState(() {
        _history = _history.withNewest(runs);
        _batches = _shownBatches;
        _iconsByProjectId = iconsByProjectId;
        _loading = false;
        _loadError = null;
      });
      // With nothing of the project loaded there is nothing to scroll.
      if (showSpinner && _batches.isEmpty) unawaited(_loadOlder());
    } on ServerRequestException catch (error) {
      if (!mounted) return;
      if (error.isUnauthorized) {
        _historyPoll?.cancel();
        await widget.trigger.onUnauthorized?.call();
        return;
      }
      setState(() {
        _loading = false;
        if (_history.runs.isEmpty) _loadError = error;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_history.runs.isEmpty) _loadError = error;
      });
    }
  }

  List<DeployBatch> get _shownBatches {
    final WorkbenchProject? project = widget.project;
    if (project == null) return _history.batches;
    return [
      for (final DeployBatch batch in _history.batches)
        ?batch.onlyProject(project.projectId),
    ];
  }

  /// Loads pages until another batch shows: one page can fall inside a single
  /// long batch and add nothing to the list.
  Future<void> _loadOlder() async {
    if (_loadingOlder || _history.reachesFirstDeploy) return;
    setState(() {
      _loadingOlder = true;
      _olderFailed = false;
    });
    final int batchesShown = _batches.length;
    try {
      while (mounted &&
          !_history.reachesFirstDeploy &&
          _batches.length <= batchesShown) {
        final DateTime startedBefore = _history.runs.last.startedAt;
        final page = await widget.trigger.listDeployHistory(
          startedBefore: startedBefore,
        );
        if (!mounted) return;
        setState(() {
          _history = _history.withOlder(page, startedBefore: startedBefore);
          _batches = _shownBatches;
        });
      }
    } catch (error) {
      if (error is ServerRequestException && error.isUnauthorized) {
        _historyPoll?.cancel();
        await widget.trigger.onUnauthorized?.call();
        return;
      }
      if (mounted) setState(() => _olderFailed = true);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<Map<String, Uint8List>> _loadIconsByProjectId() async {
    try {
      final projects = await widget.trigger.listProjects();
      return {
        for (final project in projects)
          if (project.iconPngBytes != null)
            project.projectId: project.iconPngBytes!,
      };
    } catch (_) {
      return _iconsByProjectId;
    }
  }

  /// Shows the ongoing deploy's log: beside the queue in a wide window, else
  /// on its own screen. Closing it leaves the batch it belongs to.
  void _showOngoingDeploy(DeployJob job) {
    setState(() => _selectedBatchId = null);
    _showJobLog(job);
  }

  void _showJobLog(DeployJob job) {
    if (ESplitPanes.showsBothPanes(context)) {
      setState(() => _selectedRunJob = job);
      return;
    }
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) =>
              JobScreen(trigger: widget.trigger, initialJob: job),
        ),
      ),
    );
  }

  Future<void> _showRunLog(DeployRunRecord run) async {
    try {
      final job = await widget.trigger.fetchJob(run.runId);
      if (!mounted) return;
      _showJobLog(job);
    } on ServerRequestException catch (error) {
      if (!mounted) return;
      context.textSnackBar('Could not load deploy: ${error.message}');
    } catch (error) {
      if (!mounted) return;
      context.textSnackBar('Could not load deploy: $error');
    }
  }

  /// Installs the existing build again after a failed install, else does the
  /// whole deploy again. Returns whether it started or joined the queue.
  Future<bool> _deployAgain(DeployRunRecord run) async {
    setState(() => _startingAgainRunId = run.runId);
    try {
      final installFailed = run.failure?.step == DeployFailureStep.install;
      final failedJob = installFailed
          ? await widget.trigger.fetchJob(run.runId)
          : null;
      final job = await widget.trigger.startDeploy(
        projectId: run.projectId,
        deploy: installFailed
            ? Deploy.retryingInstall(
                platform: run.platform,
                force: run.force,
                batchId: run.batchId,
                stagedFromJobId: failedJob?.stagedInstallJobId,
              )
            : Deploy.full(platform: run.platform, force: run.force),
      );
      if (!mounted) return true;
      if (job.status.isWaiting) {
        context.textSnackBar(
          'Queued ${run.appName} (${run.platform.deployTargetLabel})',
        );
      }
      await _loadHistory(showSpinner: false);
      return true;
    } on DeployAlreadyQueued catch (error) {
      if (mounted) context.textSnackBar(error.toString());
    } on ServerRequestException catch (error) {
      if (error.isUnauthorized) {
        await widget.trigger.onUnauthorized?.call();
      } else if (mounted) {
        context.textSnackBar(error.message);
      }
    } catch (error) {
      if (mounted) context.textSnackBar('Could not deploy again: $error');
    } finally {
      if (mounted) setState(() => _startingAgainRunId = null);
    }
    return false;
  }

  /// [_history] lists the newest first.
  DeployRunRecord? _laterDeployOf(DeployRunRecord run) =>
      _history.runs.firstWhereOrNull(
        (otherRun) =>
            otherRun.projectId == run.projectId &&
            otherRun.platform == run.platform &&
            otherRun.startedAt.isAfter(run.startedAt),
      );

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: ESplitPanes.showsBothPanes(context)
          ? double.infinity
          : ELayout.feedContentMaxWidth,
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'Deploys',
        subtitle: widget.project?.name,
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final bool hasQueue =
        widget.project == null && _activeDeploy.hasQueueContent;
    if (_batches.isEmpty && !hasQueue && !_loadingOlder) {
      return _withoutPastDeploys();
    }
    if (ESplitPanes.showsBothPanes(context)) return _listBesideSelected();
    return _queueThenBatches();
  }

  /// What stands in for the past deploys while there are none to show.
  Widget _withoutPastDeploys() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return ServerLoadFailureView(
        screenName: 'Deploys',
        error: _loadError!,
        onRetry: () => unawaited(_loadHistory()),
      );
    }
    return _emptyMessage(
      title: 'No past deploys',
      detail: 'Finished deploys appear here.',
    );
  }

  /// Every batch but one that so far holds only the ongoing deploy, which the
  /// queue already shows in full.
  List<DeployBatch> get _batchesBelowQueue {
    // One project's deploys are shown without the queue.
    if (widget.project != null) return _batches;
    final String? ongoingJobId = _activeDeploy.ongoing?.jobId;
    final DeployBatch? latest = _batches.firstOrNull;
    if (ongoingJobId == null || latest == null) return _batches;
    final bool onlyOngoing = latest.runs.every(
      (run) => run.runId == ongoingJobId,
    );
    return onlyOngoing ? _batches.sublist(1) : _batches;
  }

  Widget _queue() => widget.project != null
      ? const SizedBox.shrink()
      : DeployQueueSection(
          activeDeploy: _activeDeploy,
          iconsByProjectId: _iconsByProjectId,
          onOngoingSelected: _showOngoingDeploy,
        );

  Widget _queueThenBatches() {
    final List<DeployBatch> batches = _batchesBelowQueue;
    return _scrollLoadingOlder([
      _queue(),
      if (batches.isNotEmpty) ...[
        _batchDetail(
          batches.first,
          onDeployAgainRequested: (run) => unawaited(_deployAgain(run)),
        ),
        ELayout.vSpace.xl,
        DeployBatchList(
          batches: batches.sublist(1),
          iconsByProjectId: _iconsByProjectId,
          todayHeading: batches.first.startedAt.isToday
              ? 'Earlier today'
              : 'Today',
          onBatchSelected: (batch) => unawaited(_showBatchScreen(batch)),
        ),
      ],
    ]);
  }

  /// A page of [children], newest deploys first, that loads older ones as its
  /// end nears. A page too short to scroll loads them at once: its first
  /// layout reports its metrics too.
  Widget _scrollLoadingOlder(List<Widget> children) {
    return NotificationListener<Notification>(
      onNotification: (notification) {
        final ScrollMetrics? metrics = switch (notification) {
          ScrollMetricsNotification() => notification.metrics,
          ScrollUpdateNotification() => notification.metrics,
          _ => null,
        };
        if (metrics != null && metrics.extentAfter < 400 && !_olderFailed) {
          unawaited(_loadOlder());
        }
        return false;
      },
      child: EPullToRefresh(
        onRefresh: () => Future.wait([
          _activeDeploy.refresh(),
          _loadHistory(showSpinner: false),
        ]),
        child: EPageScrollView(
          selectable: false,
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...children,
              if (!_history.reachesFirstDeploy) _olderDeploysStatus(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _olderDeploysStatus() {
    return Padding(
      padding: const EdgeInsets.only(top: ELayout.spaceMd),
      child: Center(
        child: _olderFailed
            ? TextButton(
                onPressed: () => unawaited(_loadOlder()),
                child: const Text('Could not load older deploys. Try again'),
              )
            : Text('Loading older deploys', style: EText.caption),
      ),
    );
  }

  Widget _listBesideSelected() {
    final List<DeployBatch> batches = _batchesBelowQueue;
    final DeployBatch? selectedBatch =
        batches.where((batch) => batch.id == _selectedBatchId).firstOrNull ??
        batches.firstOrNull;
    return ESplitPanes(
      kind: ESplitPanesKind.browse,
      sizedSide: ESplitPaneSide.left,
      growth: const ESplitPaneGrowth(
        leftComfortWidth: 480,
        rightComfortWidth: 900,
      ),
      left: _scrollLoadingOlder([
        _queue(),
        DeployBatchList(
          batches: batches,
          iconsByProjectId: _iconsByProjectId,
          selectedBatchId: selectedBatch?.id,
          onBatchSelected: (batch) => setState(() {
            _selectedBatchId = batch == batches.first ? null : batch.id;
            _selectedRunJob = null;
          }),
        ),
      ]),
      right: _selectedPane(selectedBatch),
    );
  }

  Widget _selectedPane(DeployBatch? selectedBatch) {
    final DeployJob? runJob = _selectedRunJob;
    if (runJob != null) return _runLogPane(runJob);
    if (selectedBatch == null) return _withoutPastDeploys();
    return _selectedBatchPane(selectedBatch);
  }

  Widget _selectedBatchPane(DeployBatch batch) {
    return EPageScrollView(
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: _batchDetail(
            batch,
            onDeployAgainRequested: (run) => unawaited(_deployAgain(run)),
          ),
        ),
      ),
    );
  }

  Widget _runLogPane(DeployJob job) {
    return ESidePanel(
      title: 'Deploy',
      onDismiss: () => setState(() => _selectedRunJob = null),
      child: DeployJobDetail(
        key: ValueKey(job.jobId),
        trigger: widget.trigger,
        initialJob: job,
        inSideRail: true,
        onRetryStarted: (job) => setState(() => _selectedRunJob = job),
      ),
    );
  }

  Widget _batchDetail(
    DeployBatch batch, {
    required ValueChanged<DeployRunRecord> onDeployAgainRequested,
  }) {
    return DeployBatchDetail(
      batch: batch,
      iconsByProjectId: _iconsByProjectId,
      onRunSelected: (run) => unawaited(_showRunLog(run)),
      onDeployAgainRequested: onDeployAgainRequested,
      laterDeployOf: _laterDeployOf,
      startingAgainRunId: _startingAgainRunId,
    );
  }

  /// An earlier batch on its own page. Doing a deploy again returns to
  /// the Deploys screen, where the new batch is on top.
  Future<void> _showBatchScreen(DeployBatch batch) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (batchContext) => EScaffoldShell(
          contentMaxWidth: ELayout.feedContentMaxWidth,
          appBar: const EAppHeader(title: 'Deploys'),
          body: EPageScrollView(
            child: _batchDetail(
              batch,
              onDeployAgainRequested: (run) async {
                final bool started = await _deployAgain(run);
                if (started && batchContext.mounted) {
                  Navigator.of(batchContext).pop();
                }
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyMessage({required String title, required String detail}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.history_rounded,
              size: 48,
              color: EColors.textMuted,
            ),
            const SizedBox(height: 18),
            Text(title, style: EText.section, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            Text(detail, style: EText.body.medium, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
