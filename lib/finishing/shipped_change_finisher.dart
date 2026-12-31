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
  static const _serverScripts = 'Flutter/workbench/feedback_service/';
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
        await _sendBack(changes, outcome.message);
        return;
      }
      if (changes.first.landed == null) {
        for (final change in changes) {
          await steps.noteLanded(change, outcome);
        }
      }
      final String leftOut = await _finishLanded(outcome);
      for (final change in changes) {
        await steps.resolve(change, resolution: '${change.resolution}$leftOut');
      }
    } on FinishingFailure catch (failure) {
      await _sendBackUnfinished(changes, failure.message);
    } on FeedbackServiceFailure catch (failure) {
      await _sendBackUnfinished(changes, failure.message);
    }
  }

  Future<void> _sendBackUnfinished(
    List<ShippedChange> changes,
    String why,
  ) async {
    log(why);
    await _sendBack(changes, 'The factory could not finish this: $why');
  }

  Future<void> _sendBack(List<ShippedChange> changes, String reason) async {
    for (final change in changes) {
      await steps.sendBack(change, reason: reason);
    }
  }

  /// Resolves to what the resolutions have to add about what was left out.
  Future<String> _finishLanded(TrainOutcome outcome) async {
    if (outcome.notQueued.isNotEmpty) {
      throw FinishingFailure(
        'it is on main, but these deploys could not be queued: '
        '${outcome.notQueued.join(', ')}.',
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

  /// What runs in the home server's containers. The `mac/` scripts and tests
  /// there are not deployed.
  static bool _isServerFile(String file) =>
      file.startsWith('infra/') ||
      (file.startsWith(_serverScripts) &&
          !file.startsWith('${_serverScripts}mac/') &&
          file.endsWith('.mjs') &&
          !file.endsWith('.test.mjs'));
}
