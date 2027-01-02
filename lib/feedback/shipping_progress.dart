import 'package:ethan_utils/ethan_utils.dart';

import '../deploy/deploy_checklist.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../factory/release_train.dart';
import '../release_train/train_progress.dart';
import 'feedback_status.dart';
import 'received_feedback.dart';

/// What the Mac says of its release train and deploys, which where a shipped
/// change stands is read from.
class const ShippingReading({
  required final ReleaseTrain releaseTrain,
  required final DeployQueue deployQueue,

  /// Past deploys, newest first.
  required final List<DeployRunRecord> history,
  required final DateTime readAt,
});

/// The steps a shipped change goes through, in order.
enum ShippingStep({required final String title}) {
  handedOver(title: 'Handed to the factory'),
  checks(title: 'Release train checks'),
  install(title: 'Install'),
  resolved(title: 'Resolved'),
}

/// Where a change stands between its session handing it to the factory and the
/// item being resolved.
class const ShippingProgress({
  required final ShippingStep step,

  /// Where it is, in one line.
  required final String line,

  /// When the session handed it over; null once sent back.
  final DateTime? handedOverAt,

  /// What is known about [step], a line each.
  final List<String> details = const [],

  /// How far along it is, from 0 to 1; null when that cannot be said.
  final double? share,

  /// The factory could not finish it, and it waits at [step].
  final bool isSentBack = false,

  /// The release train's own view has more to show.
  final bool hasTrainToShow = false,
}) {
  /// Deploys of one app and platform it takes to give a time.
  static const _fewestRuns = TrainProgressReading.fewestRuns;

  /// The newest of them that count.
  static const _runsSampled = 20;

  static const _takingLonger = 'taking longer than usual';

  /// Of the bar, what is behind a change once it is on main.
  static const _landedShare = 0.7;

  /// Null for feedback the factory neither has nor has sent back. Without a
  /// [reading], as while the Mac does not answer, only what the feedback
  /// service knows is said, with no times.
  static ShippingProgress? of(
    ReceivedFeedback feedback,
    ShippingReading? reading,
  ) {
    if (feedback.sentBack case final sentBack?
        when feedback.status == FeedbackStatus.waiting ||
            feedback.status == FeedbackStatus.stopped) {
      final String next = feedback.status == FeedbackStatus.stopped
          ? 'needs you'
          : 'waiting for a session';
      return ShippingProgress(
        step: sentBack.cause.startsWith('Install')
            ? ShippingStep.install
            : ShippingStep.checks,
        line: 'Sent back: ${sentBack.cause} · $next',
        details: [sentBack.cause, '${next.capitalize} to fix it'],
        isSentBack: true,
      );
    }
    if (!feedback.isWithFactory) return null;
    if (feedback.landed case final landed?) {
      return _installing(feedback, landed, reading);
    }
    if (reading == null) {
      return ShippingProgress(
        step: ShippingStep.checks,
        line: 'With the release train',
        handedOverAt: feedback.shippedAt,
      );
    }
    return _onTrain(feedback, reading.releaseTrain, reading.readAt);
  }

  static ShippingProgress _onTrain(
    ReceivedFeedback feedback,
    ReleaseTrain releaseTrain,
    DateTime readAt,
  ) {
    final TrainRider? rider = releaseTrain.riders
        .where((rider) => rider.feedbackIds.any(feedback.id.startsWith))
        .firstOrNull;
    final TrainProgress? progress = releaseTrain.progress;
    if (rider == null || !rider.isOnTrain) {
      final bool isTrainRunning = releaseTrain.startedAt != null;
      final SecondsRange? runningLeft = progress?.left;
      return ShippingProgress(
        handedOverAt: feedback.shippedAt,
        step: ShippingStep.checks,
        line: 'Waiting for the next train',
        details: [
          if (rider == null)
            'The factory has yet to queue it'
          else if (isTrainRunning) ...[
            'One train is running ahead of it',
            if (runningLeft != null && runningLeft.high >= 1)
              'Leaves in ${runningLeft.caption}',
          ] else
            'The next train is about to leave',
        ],
        hasTrainToShow: releaseTrain.isUnderWay,
      );
    }
    final TrainStep? check = progress?.currentStep;
    if (progress == null || check == null) {
      return ShippingProgress(
        handedOverAt: feedback.shippedAt,
        step: ShippingStep.checks,
        line: 'On the train',
        hasTrainToShow: true,
      );
    }
    final int testCount = progress.steps.fold(
      0,
      (count, step) => count + step.tests.length,
    );
    final int overCount = progress.steps.fold(
      0,
      (count, step) => count + step.overCount,
    );
    final int passedChecks = progress.steps
        .where((step) => step.state == TrainTestState.passed)
        .length;
    final DateTime? checkStartedAt = check.tests
        .map((test) => test.startedAt)
        .nonNulls
        .fold<DateTime?>(
          null,
          (first, startedAt) =>
              first == null || startedAt.isBefore(first) ? startedAt : first,
        );
    final String name = progress.nameOf(check);
    return ShippingProgress(
      handedOverAt: feedback.shippedAt,
      step: ShippingStep.checks,
      line: progress.isLanding
          ? 'On the train · landing'
          : 'On the train · $name · ${progress.landingCaption}',
      details: [
        if (!progress.isLanding)
          checkStartedAt == null
              ? name
              : '$name · ${SecondsRange.secondsCaption(readAt.difference(checkStartedAt).inSeconds.toDouble())}',
        '$passedChecks of ${progress.steps.length} checks passed · '
            '${progress.landingCaption}',
      ],
      share: testCount == 0 ? null : _landedShare * overCount / testCount,
      hasTrainToShow: true,
    );
  }

  static ShippingProgress _installing(
    ReceivedFeedback feedback,
    LandedShipment landed,
    ShippingReading? reading,
  ) {
    final List<String> afterWorkout = [
      if (landed.notQueued.isNotEmpty)
        'Queued once the factory takes new work: ${landed.notQueued.map((deploy) => '${deploy.appId} on ${deploy.platform.deployTargetLabel}').join(', ')}',
      if (landed.afterAnyWorkout.isNotEmpty)
        'Workouts goes on the iPhone once no workout is open',
    ];
    if (reading == null) {
      return ShippingProgress(
        handedOverAt: feedback.shippedAt,
        step: ShippingStep.install,
        line: 'On main · installing',
        details: afterWorkout,
        share: _landedShare,
      );
    }
    final List<DeployJob> queued = [
      ...?reading.deployQueue.active,
      ...reading.deployQueue.waiting,
    ];
    final List<DeployJob> pending = [
      for (final job in queued)
        if (landed.jobIds.contains(job.jobId) && !job.status.isTerminal) job,
    ];
    final List<_Install> installs = [
      for (final jobId in landed.jobIds)
        ?_Install.of(jobId, queued: queued, history: reading.history),
    ];
    final String installed = installs
        .map((install) => install.caption)
        .join(' · ');
    final double share = landed.jobIds.isEmpty
        ? _landedShare
        : _landedShare +
              (1 - _landedShare) *
                  (landed.jobIds.length - pending.length) /
                  landed.jobIds.length;
    if (pending.isEmpty) {
      return ShippingProgress(
        handedOverAt: feedback.shippedAt,
        step: ShippingStep.install,
        line: landed.notQueued.isEmpty
            ? 'On main · finishing'
            : 'On main · install held by the factory',
        details: [if (installed.isNotEmpty) installed, ...afterWorkout],
        share: share,
      );
    }
    final String target = pending
        .where((job) => job.status.isActiveRunner)
        .map((job) => job.platform.deployTargetLabel)
        .join(' and ');
    final String doing = target.isEmpty
        ? 'waiting to install'
        : 'installing on $target';
    final DeployJob? held = pending
        .where((job) => job.hold != null)
        .firstOrNull;
    final String? time = held != null
        ? null
        : _installTime(queued, landed.jobIds, reading);
    return ShippingProgress(
      handedOverAt: feedback.shippedAt,
      step: ShippingStep.install,
      line: [
        'On main',
        if (held != null) held.hold!.caption else doing,
        ?time,
      ].join(' · '),
      details: [
        if (installed.isNotEmpty) installed,
        if (held != null) held.hold!.caption,
        if (time != null) time == _takingLonger ? time : '$time left',
        ...afterWorkout,
      ],
      share: share,
    );
  }

  /// Until the last of [jobIds] is installed: what the deploy queue takes up to
  /// it, one deploy at a time. Null when a deploy among those has too little
  /// history.
  static String? _installTime(
    List<DeployJob> queued,
    List<String> jobIds,
    ShippingReading reading,
  ) {
    final int last = queued.lastIndexWhere((job) => jobIds.contains(job.jobId));
    var low = 0.0;
    var high = 0.0;
    for (final job in queued.take(last + 1)) {
      final bool isOwn = jobIds.contains(job.jobId);
      // The queue goes past what another item's deploy waits for.
      if (job.status.isTerminal || (!isOwn && job.hold != null)) continue;
      final List<DeployRunRecord> runs = _pastRunsOf(
        job,
        reading.history,
        // Another app's deploy ahead may take any app's usual time.
        orAnyApp: !isOwn,
      );
      if (runs.length < _fewestRuns) return null;
      final List<double> wholes = [
        for (final run in runs) run.elapsed.inSeconds.toDouble(),
      ]..sort();
      if (!job.status.isActiveRunner) {
        low += TrainProgressReading.percentile(wholes, 0.1);
        high += TrainProgressReading.percentile(wholes, 0.9);
        continue;
      }
      final double elapsed = reading.readAt
          .difference(job.startedAt ?? reading.readAt)
          .inSeconds
          .toDouble();
      final (List<double> ahead, double used) = _leftByStages(
        job,
        runs,
        reading.readAt,
      );
      final double highLeft = ahead.isEmpty
          ? TrainProgressReading.percentile(wholes, 0.9) - elapsed
          : TrainProgressReading.percentile(ahead, 0.9) - used;
      if (elapsed > TrainProgressReading.percentile(wholes, 0.9) ||
          highLeft <= 0) {
        return _takingLonger;
      }
      final double lowLeft = ahead.isEmpty
          ? TrainProgressReading.percentile(wholes, 0.1) - elapsed
          : TrainProgressReading.percentile(ahead, 0.1) - used;
      low += lowLeft < 0 ? 0 : lowLeft;
      high += highLeft;
    }
    return _minutesCaption(low, high);
  }

  /// What past runs spent on the stages [job] has yet to finish, sorted, and
  /// how long it has been on the one it is at. Empty when too few runs kept
  /// their stage times.
  static (List<double>, double) _leftByStages(
    DeployJob job,
    List<DeployRunRecord> runs,
    DateTime readAt,
  ) {
    final Set<String> unfinished = {
      for (final item in job.checklist)
        if (item.status != DeployChecklistItemStatus.done &&
            item.status != DeployChecklistItemStatus.skipped)
          item.id,
    };
    if (unfinished.isEmpty) return (const [], 0);
    final List<double> left = [
      for (final run in runs)
        if (run.stageDurations.isNotEmpty)
          [
            for (final stage in run.stageDurations.entries)
              if (unfinished.contains(stage.key)) stage.value.inSeconds,
          ].fold<int>(0, (total, seconds) => total + seconds).toDouble(),
    ]..sort();
    final DateTime? activeSince = job.checklist
        .where((item) => item.status == DeployChecklistItemStatus.active)
        .firstOrNull
        ?.startedAt;
    return (
      left.length < _fewestRuns ? const [] : left,
      activeSince == null
          ? 0
          : readAt.difference(activeSince).inSeconds.toDouble(),
    );
  }

  /// Runs that built and installed, of [job]'s app and platform, or with too
  /// few of those and [orAnyApp], of its platform.
  static List<DeployRunRecord> _pastRunsOf(
    DeployJob job,
    List<DeployRunRecord> history, {
    required bool orAnyApp,
  }) {
    final List<DeployRunRecord> ofPlatform = [
      for (final run in history)
        if (run.platform == job.platform &&
            run.finishedAt != null &&
            run.outcome == DeployOutcome.succeeded)
          run,
    ];
    final List<DeployRunRecord> ofApp = [
      ...ofPlatform
          .where((run) => run.projectId == job.projectId)
          .take(_runsSampled),
    ];
    if (ofApp.length >= _fewestRuns || !orAnyApp) return ofApp;
    return [...ofPlatform.take(_runsSampled)];
  }

  /// `3m–6m`, `under 1m`.
  static String _minutesCaption(double low, double high) {
    if (high < 60) return 'under 1m';
    final int lowMinutes = (low / 60).floor();
    final int highMinutes = (high / 60).ceil();
    if (lowMinutes < 1) return 'under ${highMinutes}m';
    if (lowMinutes == highMinutes) return '${highMinutes}m';
    return '${lowMinutes}m–${highMinutes}m';
  }
}

/// One deploy a landed change queued, and how it stands.
class const _Install({
  required final DeployPlatform platform,
  required final DeployJobStatus status,
}) {
  /// Null when neither the queue nor the history read has it.
  static _Install? of(
    String jobId, {
    required List<DeployJob> queued,
    required List<DeployRunRecord> history,
  }) {
    final DeployJob? job = queued
        .where((job) => job.jobId == jobId)
        .firstOrNull;
    if (job != null) {
      return _Install(platform: job.platform, status: job.status);
    }
    final DeployRunRecord? run = history
        .where((run) => run.runId == jobId)
        .firstOrNull;
    return run == null
        ? null
        : _Install(platform: run.platform, status: run.status);
  }

  /// `Mac installed`, `iPhone building`.
  String get caption {
    final String state = switch (status) {
      DeployJobStatus.succeeded => 'installed',
      DeployJobStatus.waiting => 'queued',
      DeployJobStatus.queued || DeployJobStatus.running => 'building',
      DeployJobStatus.notOnPhone => 'not reached',
      DeployJobStatus.failed => 'failed',
      DeployJobStatus.cancelled => 'cancelled',
      DeployJobStatus.unknown => 'state unknown',
    };
    return '${platform.deployTargetLabel} $state';
  }
}
