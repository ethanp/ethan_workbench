import 'finishing_steps.dart';
import 'shipped_change.dart';

/// Takes a shipped change the rest of the way, which its session no longer does:
/// lands it, deploys what it changed and resolves the feedback. What is wrong
/// with the change goes back to a new session. When the factory itself fails,
/// the change stays shipped and the next pass takes it up again.
///
/// While the factory is paused or short of disk, a landed change that still has
/// a deploy to queue stays shipped, for a later pass to finish.
///
/// Every step can be run again: a finisher cut off midway leaves the change
/// shipped, and the next one starts from the top.
class const ShippedChangeFinisher({
  required final FinishingSteps steps,
  required final void Function(String line) log,
}) {
  /// What the home server's feedback service is built from, in Workbench. A test
  /// holds it to what the service imports.
  static const _serverSources = [
    'bin/feedback_service.dart',
    'feedback_service/Dockerfile',
    'feedback_service/build-server.sh',
    'lib/feedback/design_first_step.dart',
    'lib/feedback/feedback_review.dart',
    'lib/feedback/feedback_status.dart',
    'lib/feedback/session_progress.dart',
    'lib/feedback_service/random_id.dart',
    'lib/feedback_service/server/',
    'lib/feedback_service/session_contract.dart',
  ];
  static final _migration = RegExp(r'^Flutter/[^/]+/db/migrations/.+\.sql$');

  /// [changes] were shipped from one copy of the code, so they land together
  /// and share what became of it: all landed already, or none.
  Future<void> finish(List<ShippedChange> changes) async {
    try {
      await _finishOrSendBack(changes);
    } on Exception catch (error) {
      log('Left for the next pass: $error');
      for (final change in changes) {
        try {
          await steps.noteStall(change, reason: '$error');
        } on Exception catch (unrecorded) {
          log('The failed pass was not recorded: $unrecorded');
        }
      }
    }
  }

  Future<void> _finishOrSendBack(List<ShippedChange> changes) async {
    try {
      // Landing again would find nothing new, and so nothing to deploy.
      final TrainOutcome outcome =
          changes.first.landed ?? await steps.land(changes);
      if (changes.first.landed == null) log(outcome.message);
      if (!outcome.isLanded) {
        await _sendBack(
          changes,
          outcome.message,
          cause: outcome.cause ?? 'The release train did not take it',
        );
        return;
      }
      if (changes.first.landed == null) await _noteLanded(changes, outcome);
      if (outcome.hasDeploysToQueue && await _isDeployHeld()) return;
      var isDaemonBehind = false;
      final String? skippedInstall;
      try {
        skippedInstall = await _finishLanded(changes, outcome);
      } finally {
        // Last, so that it takes its deploys and runs first. Also when a step
        // failed: what landed stays on main.
        isDaemonBehind = !await steps.restartDaemonRunning(outcome.files);
      }
      if (skippedInstall == null) return;
      final String leftOut = isDaemonBehind
          ? '$skippedInstall The daemon could not be restarted and still runs '
                'the old code.'
          : skippedInstall;
      await _forEachCurrent(
        changes,
        (change) =>
            steps.resolve(change, resolution: '${change.resolution}$leftOut'),
      );
      // Before resolving: cut off between the two, what is recorded on the
      // item is enough to finish it again.
      await steps.noteLandingFinished(changes.first);
    } on FinishingFailure catch (failure) {
      log(failure.message);
      await _sendBack(
        changes,
        'The factory could not finish this: ${failure.message}',
        cause: failure.cause,
      );
    }
  }

  Future<void> _sendBack(
    List<ShippedChange> changes,
    String reason, {
    required String cause,
  }) => _forEachCurrent(
    changes,
    (change) => steps.sendBack(change, reason: reason, cause: cause),
  );

  Future<void> _forEachCurrent(
    List<ShippedChange> changes,
    Future<void> Function(ShippedChange change) report,
  ) async {
    for (final change in changes) {
      try {
        await report(change);
      } on SupersededShipment catch (superseded) {
        log('${change.feedbackId}: ${superseded.message}');
      }
    }
  }

  Future<void> _noteLanded(
    List<ShippedChange> changes,
    TrainOutcome outcome,
  ) async {
    // What is on main is installed even if a newer ship has come since.
    await _forEachCurrent(
      changes,
      (change) => steps.noteLanded(change, outcome),
    );
  }

  Future<bool> _isDeployHeld() async {
    final String? reason = await steps.reasonNotToDeploy();
    if (reason != null) log('Waiting to queue its deploys: $reason');
    return reason != null;
  }

  /// Queues what the train could not and records it on [changes]. Resolves to
  /// null when the factory came to hold new work meanwhile: the rest waits.
  /// Any other refusal is thrown, for the next pass to try again.
  Future<TrainOutcome?> _queueRest(
    List<ShippedChange> changes,
    TrainOutcome outcome,
  ) async {
    final List<String> jobIds = [...outcome.jobIds];
    final List<UnqueuedDeploy> refused = [];
    final List<String> failures = [];
    for (final deploy in outcome.notQueued) {
      try {
        final String? jobId = await steps.queueDeploy(deploy);
        if (jobId != null) jobIds.add(jobId);
      } on FinishingInterrupted catch (failure) {
        refused.add(deploy);
        failures.add(
          '${deploy.appId} ${deploy.platform.name} (${failure.message})',
        );
      }
    }
    final TrainOutcome queued = outcome.withQueued(
      jobIds: jobIds,
      notQueued: refused,
    );
    await _noteLanded(changes, queued);
    if (refused.isEmpty) return queued;
    if (await _isDeployHeld()) return null;
    throw FinishingInterrupted(
      'These deploys could not be queued: ${failures.join(', ')}.',
    );
  }

  /// Resolves to what the resolutions have to add about what was left out, or
  /// to null when a deploy has to wait for the factory to take new work.
  Future<String?> _finishLanded(
    List<ShippedChange> changes,
    TrainOutcome landed,
  ) async {
    final TrainOutcome? outcome = landed.notQueued.isEmpty
        ? landed
        : await _queueRest(changes, landed);
    if (outcome == null) return null;
    // Before the apps that write the new columns reach a device.
    for (final file in outcome.files.where(isMigration)) {
      await steps.migrate(file);
      await steps.noteMigrated(changes.first, file);
    }
    if (outcome.files.any(isServerFile)) await steps.deployServer();
    if (outcome.jobIds.isNotEmpty) await steps.waitForDeploys(outcome.jobIds);
    var isPhoneLeftOut = false;
    if (outcome.afterAnyWorkout.isNotEmpty) {
      try {
        isPhoneLeftOut = !await steps.installWorkoutsOnPhone();
      } on FinishingInterrupted {
        // It waits for sessions and the workout first, long enough for a pause.
        if (await _isDeployHeld()) return null;
        rethrow;
      }
    }
    await steps.refreshRunningApps(outcome.files);
    if (!isPhoneLeftOut) return '';
    return ' Not installed on the iPhone: a workout stayed open.';
  }

  static bool isMigration(String file) => _migration.hasMatch(file);

  /// What runs in the home server's containers.
  static bool isServerFile(String file) =>
      file.startsWith('infra/') ||
      _serverSources.any(
        (source) => source.endsWith('/')
            ? file.startsWith('Flutter/workbench/$source')
            : file == 'Flutter/workbench/$source',
      );
}
