import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import 'deploy.dart';
import 'deploy_batch.dart';
import 'deploy_batch_detail.dart';
import 'deploy_batch_list.dart';
import 'deploy_errors.dart';
import 'deploy_failure.dart';
import 'deploy_job.dart';
import 'deploy_run_record.dart';
import 'deploy_trigger.dart';
import 'job_screen.dart';
import 'loaded_deploy_history.dart';
import '../phone/deploy_http_client.dart';
import '../phone/server_unreachable_notice.dart';

/// Did the last deploys succeed? The latest batch in full, then earlier ones
/// in a line each. A wide window lists the batches beside the selected one.
class const DeployHistoryScreen({
  super.key,
  required final DeployTrigger trigger,

  /// Called when the number of failed deploys in the latest batch changes, for
  /// the count on the History tab.
  final ValueChanged<int>? onLatestBatchFailuresChanged,
}) extends StatefulWidget {
  @override
  State<DeployHistoryScreen> createState() => _DeployHistoryScreenState();
}

class _DeployHistoryScreenState() extends State<DeployHistoryScreen> {
  LoadedDeployHistory _history = LoadedDeployHistory.none;
  List<DeployBatch> _batches = const [];
  int _latestBatchFailures = 0;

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
        _batches = _history.batches;
        _iconsByProjectId = iconsByProjectId;
        _loading = false;
        _loadError = null;
      });
      _reportLatestBatchFailures();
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
          _batches = _history.batches;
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

  void _reportLatestBatchFailures() {
    final int failures = _batches.firstOrNull?.failedRuns.length ?? 0;
    if (failures == _latestBatchFailures) return;
    _latestBatchFailures = failures;
    widget.onLatestBatchFailuresChanged?.call(failures);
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

  Future<void> _showRunDeployPanel(DeployRunRecord run) async {
    try {
      final job = await widget.trigger.fetchJob(run.runId);
      if (!mounted) return;
      if (!ESplitPanes.showsBothPanes(context)) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (context) =>
                JobScreen(trigger: widget.trigger, initialJob: job),
          ),
        );
        return;
      }
      setState(() => _selectedRunJob = job);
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
      final job = await widget.trigger.startDeploy(
        projectId: run.projectId,
        deploy: run.failure?.step == DeployFailureStep.install
            ? Deploy.retryingInstall(platform: run.platform, force: run.force)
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

  bool _isDeployedAgainSince(DeployRunRecord run) => _history.runs.any(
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
      appBar: const EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'History',
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading && _history.runs.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null && _history.runs.isEmpty) {
      return ServerLoadFailureView(
        screenName: 'Deploy history',
        error: _loadError!,
        onRetry: () => unawaited(_loadHistory()),
      );
    }
    if (_history.runs.isEmpty) {
      return _emptyMessage(
        title: 'No deploys yet',
        detail: 'Deploys appear here once one has started.',
      );
    }
    if (ESplitPanes.showsBothPanes(context)) return _batchesBesideSelected();
    return _latestThenEarlierBatches();
  }

  Widget _latestThenEarlierBatches() {
    return _scrollLoadingOlder([
      _batchDetail(
        _batches.first,
        onDeployAgainRequested: (run) => unawaited(_deployAgain(run)),
      ),
      ELayout.vSpace.xl,
      DeployBatchList(
        batches: _batches.sublist(1),
        iconsByProjectId: _iconsByProjectId,
        todayHeading: _batches.first.startedAt.isToday
            ? 'Earlier today'
            : 'Today',
        onBatchSelected: (batch) => unawaited(_showBatchScreen(batch)),
      ),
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
        onRefresh: () => _loadHistory(showSpinner: false),
        child: EPageScrollView(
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

  Widget _batchesBesideSelected() {
    final DeployBatch selectedBatch = _batches.firstWhere(
      (batch) => batch.id == _selectedBatchId,
      orElse: () => _batches.first,
    );
    return ESplitPanes(
      kind: ESplitPanesKind.browse,
      sizedSide: ESplitPaneSide.left,
      growth: const ESplitPaneGrowth(
        leftComfortWidth: 480,
        rightComfortWidth: 900,
      ),
      left: _scrollLoadingOlder([
        DeployBatchList(
          batches: _batches,
          iconsByProjectId: _iconsByProjectId,
          selectedBatchId: selectedBatch.id,
          onBatchSelected: (batch) => setState(() {
            _selectedBatchId = batch == _batches.first ? null : batch.id;
            _selectedRunJob = null;
          }),
        ),
      ]),
      right: _selectedRunJob == null
          ? _selectedBatchPane(selectedBatch)
          : _runLogPane(_selectedRunJob!),
    );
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
      onRunSelected: (run) => unawaited(_showRunDeployPanel(run)),
      onDeployAgainRequested: onDeployAgainRequested,
      isDeployedAgainSince: _isDeployedAgainSince,
      startingAgainRunId: _startingAgainRunId,
    );
  }

  /// An earlier batch on its own page. Doing a deploy again returns to
  /// History, where the new batch is on top.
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
