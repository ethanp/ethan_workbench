import '../feedback_service/feedback_service_client.dart';
import 'finishing_steps.dart';
import 'shipped_change.dart';

/// Takes a shipped change the rest of the way, which its session no longer does:
/// lands it, deploys what it changed and resolves the feedback. What fails goes
/// back to a new session.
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
        for (final change in changes) {
          await steps.noteLanded(change, outcome);
        }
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
      for (final change in changes) {
        await steps.resolve(change, resolution: '${change.resolution}$leftOut');
      }
    } on FinishingFailure catch (failure) {
      await _sendBackUnfinished(changes, failure.message, cause: failure.cause);
    } on FeedbackServiceFailure catch (failure) {
      await _sendBackUnfinished(changes, failure.message);
    }
  }

  Future<void> _sendBackUnfinished(
    List<ShippedChange> changes,
    String why, {
    String cause = 'The factory could not finish it',
  }) async {
    log(why);
    await _sendBack(
      changes,
      'The factory could not finish this: $why',
      cause: cause,
    );
  }

  Future<void> _sendBack(
    List<ShippedChange> changes,
    String reason, {
    required String cause,
  }) async {
    for (final change in changes) {
      await steps.sendBack(change, reason: reason, cause: cause);
    }
  }

  /// Resolves to what the resolutions have to add about what was left out.
  Future<String> _finishLanded(TrainOutcome outcome) async {
    if (outcome.notQueued.isNotEmpty) {
      throw FinishingFailure(
        'it is on main, but these deploys could not be queued: '
        '${outcome.notQueued.join(', ')}.',
        cause: 'Install could not be queued',
      );
    }
    // Before the apps that write the new columns reach a device.
    for (final file in outcome.files.where(_migration.hasMatch)) {
      await steps.migrate(file);
    }
    if (outcome.files.any(_isServerFile)) await steps.deployServer();
    if (outcome.jobIds.isNotEmpty) await steps.waitForDeploys(outcome.jobIds);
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
