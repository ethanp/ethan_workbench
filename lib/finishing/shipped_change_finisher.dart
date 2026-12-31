import 'finishing_steps.dart';
import 'shipped_change.dart';

/// Takes a shipped change the rest of the way, which its session no longer does:
/// lands it, deploys what it changed and resolves the feedback. What is wrong
/// with the change goes back to a new session. When the factory itself fails,
/// the change stays shipped and the next pass takes it up again.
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
      log(outcome.message);
      if (!outcome.isLanded) {
        await _sendBack(
          changes,
          outcome.message,
          cause: outcome.cause ?? 'The release train did not take it',
        );
        return;
      }
      if (changes.first.landed == null) {
        // What is on main is installed even if a newer ship has come since.
        await _forEachCurrent(
          changes,
          (change) => steps.noteLanded(change, outcome),
        );
      }
      var isDaemonBehind = false;
      final String skippedInstall;
      try {
        skippedInstall = await _finishLanded(outcome);
      } finally {
        // Last, so that it takes its deploys and runs first. Also when a step
        // failed: what landed stays on main.
        isDaemonBehind = !await steps.restartDaemonRunning(outcome.files);
      }
      final String leftOut = isDaemonBehind
          ? '$skippedInstall The daemon could not be restarted and still runs '
                'the old code.'
          : skippedInstall;
      await _forEachCurrent(
        changes,
        (change) =>
            steps.resolve(change, resolution: '${change.resolution}$leftOut'),
      );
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

  /// Resolves to what the resolutions have to add about what was left out.
  Future<String> _finishLanded(TrainOutcome outcome) async {
    // Before the apps that write the new columns reach a device.
    for (final file in outcome.files.where(_migration.hasMatch)) {
      await steps.migrate(file);
    }
    if (outcome.files.any(_isServerFile)) await steps.deployServer();
    if (outcome.jobIds.isNotEmpty) await steps.waitForDeploys(outcome.jobIds);
    // Each is `<app> <platform> (<why>)`.
    for (final unqueued in outcome.notQueued) {
      final [appId, platform, ...] = unqueued.split(' ');
      await steps.deploy(appId: appId, platform: platform);
    }
    final bool isPhoneLeftOut =
        outcome.afterAnyWorkout.isNotEmpty &&
        !await steps.installWorkoutsOnPhone();
    await steps.refreshRunningApps(outcome.files);
    if (!isPhoneLeftOut) return '';
    return ' Not installed on the iPhone: a workout stayed open.';
  }

  /// What runs in the home server's containers.
  static bool _isServerFile(String file) =>
      file.startsWith('infra/') ||
      _serverSources.any(
        (source) => source.endsWith('/')
            ? file.startsWith('Flutter/workbench/$source')
            : file == 'Flutter/workbench/$source',
      );
}
