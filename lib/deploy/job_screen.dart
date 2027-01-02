import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../build/build_requester.dart';
import '../mac_status/mac_status_kind.dart';
import '../mac_status/one_read_at_a_time.dart';
import '../phone/mac_presence.dart';
import '../phone/server_request_exception.dart';
import '../phone/synced_workbench_data.dart';
import '../ui/workbench_domain_appearance.dart';
import '../ui/widgets/deploy_platform_controls.dart';
import '../ui/widgets/deploy_progress_checklist.dart';
import '../ui/widgets/status_pill.dart';
import 'deploy.dart';
import 'deploy_errors.dart';
import 'deploy_install_retry.dart';
import 'deploy_install_retry_notice.dart';
import 'deploy_job.dart';
import 'deploy_trigger.dart';
import 'deployed_changes_summary.dart';

const _log = ELogger('DeployJobDetail');

/// Live job status + build log. Full-screen ([JobScreen]) or a pane in a wide window.
class const DeployJobDetail({
  super.key,
  required final DeployTrigger trigger,
  required final DeployJob initialJob,

  /// Fired once when the job first reaches a terminal status.
  final VoidCallback? onBecameTerminal,

  /// Fired when Retry starts an active deploy (not a wait-queue enqueue).
  final void Function(DeployJob job)? onRetryStarted,

  /// Side-rail job detail (no scaffold).
  final bool inSideRail = false,
}) extends StatefulWidget {
  @override
  State<DeployJobDetail> createState() => _DeployJobDetailState();
}

class _DeployJobDetailState() extends State<DeployJobDetail> {
  late DeployJob _job;
  StreamSubscription<void>? _statusChanges;
  StreamSubscription<String>? _liveLogUpdates;

  /// From [DeployTrigger.watchLiveLog]; null until it has told any.
  String? _liveLog;
  late final _refreshJob = OneReadAtATime(_readJob);
  StreamSubscription<DeployJob>? _jobUpdatesSubscription;
  String? _errorMessage;
  var _streamEventCount = 0;
  var _reportedTerminal = false;
  var _retrying = false;
  var _retryingInstall = false;

  /// Parsed from the log only when its length changes; the log grows by
  /// many small chunks and is read on every rebuild.
  var _installRetriesLogLength = -1;
  var _installRetries = <DeployInstallRetry>[];

  List<DeployInstallRetry> get _installRetriesInLog {
    if (_installRetriesLogLength != _job.log.length) {
      _installRetriesLogLength = _job.log.length;
      _installRetries = DeployInstallRetry.allIn(_job.log);
    }
    return _installRetries;
  }

  @override
  void initState() {
    super.initState();
    _job = widget.initialJob;
    _reportedTerminal = _job.status.isTerminal;
    _log.log(
      'open initial=${_job.debugSummary} '
      'inSideRail=${widget.inSideRail} '
      'jobUpdates=${widget.trigger.jobUpdates != null}',
    );
    if (_job.status.isTerminal) return;

    final jobUpdates = widget.trigger.jobUpdates;
    if (jobUpdates != null) {
      _jobUpdatesSubscription = jobUpdates.listen(_showStreamedJobIfThisJob);
    }

    _followStatus();
  }

  @override
  void didUpdateWidget(covariant DeployJobDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialJob.jobId == widget.initialJob.jobId) return;
    unawaited(_watchThisJob(widget.initialJob));
  }

  @override
  void dispose() {
    _log.log(
      'dispose jobId=${_job.jobId} status=${_job.status.name} '
      'streamEvents=$_streamEventCount',
    );
    _stopFollowing();
    unawaited(_jobUpdatesSubscription?.cancel());
    super.dispose();
  }

  void _followStatus() {
    _statusChanges = widget.trigger.statusUpdates
        .changes(
          {MacStatusKind.deployQueue},
          withDeployHistory: true,
          pollEvery: const Duration(seconds: 2),
        )
        .listen((_) => unawaited(_refreshJob()));
    _liveLogUpdates = widget.trigger.watchLiveLog
        ?.call(_job.jobId)
        .listen((log) => setState(() => _liveLog = log));
    unawaited(_refreshJob());
  }

  void _stopFollowing() {
    unawaited(_statusChanges?.cancel());
    unawaited(_liveLogUpdates?.cancel());
  }

  /// The recorded log of a finished deploy is its whole log. Until then it is
  /// behind the live one.
  String get _shownLog =>
      _job.status.isTerminal ? _job.log : _liveLog ?? _job.log;

  void _showStreamedJobIfThisJob(DeployJob job) {
    if (!mounted) return;
    _streamEventCount += 1;
    if (job.jobId != _job.jobId) {
      _log.warn(
        'ignored stream event #$_streamEventCount '
        'wanted=${_job.jobId} got=${job.debugSummary}',
      );
      return;
    }
    final statusChanged = job.status != _job.status;
    final logGrew = job.log.length != _job.log.length;
    if (statusChanged ||
        _streamEventCount == 1 ||
        _streamEventCount % 25 == 0) {
      _log.log(
        'apply stream #$_streamEventCount ${job.debugSummary}'
        '${logGrew ? ' (log delta)' : ''}',
      );
    }
    _showJob(job);
    if (job.status.isTerminal) {
      unawaited(_jobUpdatesSubscription?.cancel());
      _jobUpdatesSubscription = null;
    }
  }

  Future<void> _readJob() async {
    try {
      final job = await widget.trigger.fetchJob(_job.jobId);
      if (!mounted) return;
      if (job.status != _job.status || job.log.length != _job.log.length) {
        _log.log('poll refresh ${job.debugSummary}');
      }
      _showJob(job);
      if (job.status.isTerminal) {
        _stopFollowing();
      }
    } on ServerRequestException catch (error) {
      if (!mounted) return;
      _log.warn('poll refresh failed: ${error.message}', error);
      // The unreachable strip says it; the job stays as last heard.
      if (error is ServerUnreachableException || error is NotSyncedYet) return;
      if (error.isNotFound) _stopWatchingMissingJob();
      setState(() => _errorMessage = error.message);
    } on DeployJobNotFound catch (error) {
      if (!mounted) return;
      _log.warn('poll refresh failed: $error');
      _stopWatchingMissingJob();
      setState(() => _errorMessage = error.toString());
    } catch (error, stackTrace) {
      if (!mounted) return;
      _log.warn('poll refresh failed', error, stackTrace);
      setState(() => _errorMessage = error.toString());
    }
  }

  /// The daemon no longer knows this job (not active, queued, or in the
  /// ledger), so no later poll or stream event can ever find it.
  void _stopWatchingMissingJob() {
    _stopFollowing();
    unawaited(_jobUpdatesSubscription?.cancel());
    _jobUpdatesSubscription = null;
  }

  void _showJob(DeployJob job) {
    setState(() {
      _job = job;
      _errorMessage = null;
    });
    if (job.status.isTerminal && !_reportedTerminal) {
      _reportedTerminal = true;
      widget.onBecameTerminal?.call();
    }
  }

  Future<void> _retryDeploy(Deploy deploy) async {
    if (_retrying || !_job.status.isTerminal) return;
    setState(() {
      _retrying = true;
      _retryingInstall = deploy.installStep.existingBuild;
    });
    _log.log(
      'retry ${_job.projectId} ${_job.platform.name} '
      'force=${deploy.force} ${deploy.installStep.existingBuild ? deploy.install.logDetail : 'full'}',
    );
    try {
      final job = await widget.trigger.startDeploy(
        projectId: _job.projectId,
        deploy: deploy,
      );
      if (!mounted) return;
      if (job.status.isWaiting) {
        setState(() => _retrying = false);
        context.textSnackBar(
          'Queued ${_job.projectName} (${_job.platform.label})',
        );
        return;
      }
      final onRetryStarted = widget.onRetryStarted;
      if (onRetryStarted != null) {
        setState(() => _retrying = false);
        onRetryStarted(job);
        return;
      }
      await _watchThisJob(job);
    } on DeployAlreadyQueued catch (error) {
      if (!mounted) return;
      setState(() => _retrying = false);
      context.textSnackBar(error.toString());
    } on ServerRequestException catch (error) {
      if (!mounted) return;
      setState(() => _retrying = false);
      context.textSnackBar(error.message);
    } catch (error, stackTrace) {
      if (!mounted) return;
      _log.warn('retry failed', error, stackTrace);
      setState(() => _retrying = false);
      context.textSnackBar(error.toString());
    }
  }

  Future<void> _watchThisJob(DeployJob job) async {
    _stopFollowing();
    await _jobUpdatesSubscription?.cancel();
    _jobUpdatesSubscription = null;
    _streamEventCount = 0;
    _reportedTerminal = job.status.isTerminal;
    setState(() {
      _job = job;
      _liveLog = null;
      _errorMessage = null;
      _retrying = false;
    });
    if (job.status.isTerminal) return;

    final jobUpdates = widget.trigger.jobUpdates;
    if (jobUpdates != null) {
      _jobUpdatesSubscription = jobUpdates.listen(_showStreamedJobIfThisJob);
    }
    _followStatus();
  }

  @override
  Widget build(BuildContext context) {
    return ShowsMacStatus(
      statusUpdates: widget.trigger.statusUpdates,
      kinds: _job.status.isTerminal
          ? const {}
          : const {MacStatusKind.deployQueue},
      child: widget.inSideRail ? _sideRailBody() : _screen(),
    );
  }

  Widget _screen() {
    return EScaffoldShell(
      appBar: AppBar(
        title: Text(_job.projectName, style: EText.title),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => unawaited(_refreshJob()),
            icon: const Icon(Icons.refresh_rounded),
          ),
          const FeedbackButton(),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: _detailColumn(),
      ),
    );
  }

  Widget _sideRailBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sideRailHeader(),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              ELayout.spaceMd,
              0,
              ELayout.spaceMd,
              ELayout.spaceMd,
            ),
            child: _detailColumn(),
          ),
        ),
      ],
    );
  }

  Widget _sideRailHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ELayout.spaceMd,
        ELayout.spaceSm,
        ELayout.spaceXs,
        ELayout.spaceSm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _job.projectName,
              style: EText.sectionTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => unawaited(_refreshJob()),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            color: EColors.textMuted,
          ),
        ],
      ),
    );
  }

  Widget _detailColumn() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The checklist grows a row per deploy step; in short viewports
            // let everything above the log (status, notices, "Build log"
            // title) scroll within half the height instead of overflowing
            // and starving the log console.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _statusHeader(),
                    if (_installRetriesInLog.isNotEmpty) ...[
                      ELayout.vSpace.md,
                      DeployInstallRetryNotice(
                        retry: _installRetriesInLog.first,
                        jobStatus: _job.status,
                      ),
                    ],
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _errorMessage!,
                        style: EText.body.medium.copyWith(
                          color: EColors.danger,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text('Build log', style: EText.sectionTitle),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
            Expanded(
              child: LogConsole(
                log: _shownLog,
                emptyMessage: MacPresence.isAway(context)
                    ? 'Its log is on the Mac, which is away.'
                    : '(waiting for logs…)',
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _statusHeader() {
    return ESurface(
      kind: ESurfaceKind.panel,
      padding: const EdgeInsets.all(ELayout.spaceMd + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // As wide as the log under it.
          SizedBox(width: double.infinity, child: _statusSummaryRow()),
          if (_job.requestedBy != BuildRequester.unknownClient) ...[
            ELayout.vSpace.sm,
            DeployedChangesSummary(
              requestedBy: _job.requestedBy,
              changes: _job.changes,
            ),
          ],
          if (_job.checklist.isNotEmpty) ...[
            const SizedBox(height: ELayout.spaceMd + 2),
            DeployProgressChecklist(items: _job.checklist),
          ],
          if (_job.status == DeployJobStatus.notOnPhone) ...[
            const SizedBox(height: ELayout.spaceMd + 2),
            _installLaterAction(),
          ],
          if (_job.status.endedWithoutDeploying) ...[
            const SizedBox(height: ELayout.spaceMd + 2),
            _retryActions(),
          ],
        ],
      ),
    );
  }

  Widget _statusSummaryRow() {
    return Wrap(
      spacing: 10,
      runSpacing: ELayout.spaceSm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!_job.status.isTerminal && MacPresence.isAway(context))
          const StatusPill(label: 'Was deploying', tone: EStatusTone.muted)
        else
          StatusPill.job(_job.status),
        DeployPlatformBadge(platform: _job.platform),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_job.modeLabel, style: EText.body.medium),
            if (_job.exitCode != null &&
                _job.status != DeployJobStatus.notOnPhone)
              Text('Exit ${_job.exitCode}', style: EText.caption),
          ],
        ),
      ],
    );
  }

  Widget _installLaterAction() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Built. The iPhone was not on the home network or a cable.',
          style: EText.body.medium,
        ),
        ELayout.vSpace.sm,
        _retryButton(
          icon: Icons.phone_iphone_rounded,
          title: 'Install on iPhone',
          subtitle: 'Once it is home; no rebuild',
          deploy: Deploy.retryingInstall(
            platform: _job.platform,
            force: _job.force,
            batchId: _job.asDeploy.batchId,
            stagedFromJobId: _job.stagedInstallJobId,
          ),
        ),
      ],
    );
  }

  Widget _retryActions() {
    final retry = _job.installStep?.install.retry(
      force: _job.force,
      batchId: _job.asDeploy.batchId,
      stagedFromJobId: _job.stagedInstallJobId,
    );
    final full = Deploy.full(platform: _job.platform, force: _job.force);
    if (retry == null) {
      return _retryButton(
        icon: Icons.replay_rounded,
        title: 'Retry',
        subtitle: '${_job.platform.label} deploy',
        deploy: full,
      );
    }
    return Column(
      children: [
        _retryButton(
          icon: Icons.replay_rounded,
          title: 'Retry',
          subtitle: retry.installStep.label,
          deploy: retry,
        ),
        ELayout.vSpace.sm,
        _retryButton(
          icon: Icons.refresh_rounded,
          title: 'Full retry',
          subtitle: _job.force ? 'Force rebuild' : 'Rebuild and install',
          deploy: full,
        ),
      ],
    );
  }

  Widget _retryButton({
    required IconData icon,
    required String title,
    required String subtitle,
    required Deploy deploy,
  }) {
    final platform = _job.platform;
    final thisButtonBusy =
        _retrying && _retryingInstall == deploy.installStep.existingBuild;
    final accent = _retrying ? EColors.textMuted : platform.accent;
    return NeedsMac(
      child: ETintedAction.compact(
        accent: accent,
        icon: icon,
        title: title,
        subtitle: subtitle,
        onActivated: _retrying ? null : () => unawaited(_retryDeploy(deploy)),
        trailing: thisButtonBusy
            ? Icon(Icons.hourglass_empty_rounded, size: 14, color: accent)
            : null,
      ),
    );
  }
}

/// Full-screen job route (phone / compact).
class const JobScreen({
  required final DeployTrigger trigger,
  required final DeployJob initialJob,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return DeployJobDetail(trigger: trigger, initialJob: initialJob);
  }
}
