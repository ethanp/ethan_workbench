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
  /// Newest first.
  List<DeployRunRecord> _runs = const [];
  List<DeployBatch> _batches = const [];
  int _latestBatchFailures = 0;

  /// Null follows the latest batch.
  String? _selectedBatchId;
  String? _startingAgainRunId;
  Map<String, Uint8List> _iconsByProjectId = const {};
  bool _loading = true;
  Object? _loadError;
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
        _runs = runs;
        _batches = DeployBatch.newestFirst(runs);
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
        if (_runs.isEmpty) _loadError = error;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_runs.isEmpty) _loadError = error;
      });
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

  bool _isDeployedAgainSince(DeployRunRecord run) => _runs.any(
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
    if (_loading && _runs.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null && _runs.isEmpty) {
      return ServerLoadFailureView(
        screenName: 'Deploy history',
        error: _loadError!,
        onRetry: () => unawaited(_loadHistory()),
      );
    }
    if (_runs.isEmpty) {
      return _emptyMessage(
        title: 'No deploys yet',
        detail: 'Deploys appear here once one has started.',
      );
    }
    if (ESplitPanes.showsBothPanes(context)) return _batchesBesideSelected();
    return _latestThenEarlierBatches();
  }

  Widget _latestThenEarlierBatches() {
    return EPullToRefresh(
      onRefresh: () => _loadHistory(showSpinner: false),
      child: EPageScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _batchDetail(
              _batches.first,
              onDeployAgainRequested: (run) => unawaited(_deployAgain(run)),
            ),
            ELayout.vSpace.xl,
            DeployBatchList(
              batches: _batches.sublist(1),
              todayHeading: _batches.first.startedAt.isToday
                  ? 'Earlier today'
                  : 'Today',
              onBatchSelected: (batch) => unawaited(_showBatchScreen(batch)),
            ),
          ],
        ),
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
      left: EPullToRefresh(
        onRefresh: () => _loadHistory(showSpinner: false),
        child: EPageScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: DeployBatchList(
            batches: _batches,
            selectedBatchId: selectedBatch.id,
            onBatchSelected: (batch) => setState(() {
              _selectedBatchId = batch == _batches.first ? null : batch.id;
              _selectedRunJob = null;
            }),
          ),
        ),
      ),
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
