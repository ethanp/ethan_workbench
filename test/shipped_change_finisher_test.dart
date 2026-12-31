import 'package:path/path.dart' as path;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/finishing/finishing_steps.dart';
import 'package:workbench/finishing/shipped_change.dart';
import 'package:workbench/finishing/shipped_change_finisher.dart';

class _RecordedSteps implements FinishingSteps {
  _RecordedSteps(
    this.outcome, {
    this.isWorkoutOpen = false,
    this.isDaemonStuck = false,
    this.failingStep,
  });

  final TrainOutcome outcome;
  final bool isWorkoutOpen;
  final bool isDaemonStuck;
  final String? failingStep;
  final List<String> done = [];
  final List<String> causes = [];

  Future<void> _step(String step) async {
    if (step == failingStep) throw FinishingFailure('$step failed');
    done.add(step);
  }

  @override
  Future<TrainOutcome> land(List<ShippedChange> changes) async => outcome;
  @override
  Future<void> noteLanded(ShippedChange change, TrainOutcome outcome) =>
      _step('note landed');
  @override
  Future<void> migrate(String migrationPath) => _step('migrate');
  @override
  Future<void> deployServer() => _step('server');
  @override
  Future<void> waitForDeploys(List<String> jobIds) => _step('wait');
  @override
  Future<bool> installWorkoutsOnPhone() async {
    await _step('workouts');
    return !isWorkoutOpen;
  }

  @override
  Future<void> refreshRunningApps(List<String> landedFiles) => _step('refresh');
  @override
  Future<bool> restartDaemonRunning(List<String> landedFiles) async {
    done.add('daemon');
    return !isDaemonStuck;
  }

  @override
  Future<void> resolve(ShippedChange change, {required String resolution}) =>
      _step('resolve: $resolution');
  @override
  Future<void> sendBack(
    ShippedChange change, {
    required String reason,
    required String cause,
  }) {
    causes.add(cause);
    return _step('send back: $reason');
  }
}

const _change = ShippedChange(
  feedbackId: 'a',
  apps: ['workbench'],
  resolution: 'Fixed.',
  changeSummary: 'Fixed.',
);

Future<List<String>> _finished(_RecordedSteps steps) async {
  await ShippedChangeFinisher(steps: steps, log: (_) {}).finish([_change]);
  return steps.done;
}

void main() {
  test('migrates before the server and the deploys, then resolves', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(
        isLanded: true,
        message: 'On main',
        files: [
          'Flutter/books/db/migrations/002_add.sql',
          'Flutter/workbench/lib/feedback_service/server/feedback_server.dart',
        ],
        jobIds: ['job'],
      ),
    );
    expect(await _finished(steps), [
      'note landed',
      'migrate',
      'server',
      'wait',
      'refresh',
      'daemon',
      'resolve: Fixed.',
    ]);
  });

  test('scripts that run on the Mac deploy no server', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(
        isLanded: true,
        message: 'On main',
        files: [
          'Flutter/workbench/feedback_service/mac/feedback-copy.sh',
          'Flutter/workbench/test/feedback_service/shipment_test.dart',
        ],
      ),
    );
    expect(await _finished(steps), [
      'note landed',
      'refresh',
      'daemon',
      'resolve: Fixed.',
    ]);
  });

  test('a change to any file the server is built from redeploys it', () async {
    final Set<String> built = {};
    void follow(String file) {
      if (!built.add(file)) return;
      for (final directive in RegExp(
        r"^(?:import|export|part) '([^']+)'",
        multiLine: true,
      ).allMatches(File(file).readAsStringSync())) {
        final String imported = directive.group(1)!;
        if (imported.startsWith('package:workbench/')) {
          follow(imported.replaceFirst('package:workbench/', 'lib/'));
        } else if (!imported.contains(':')) {
          follow(path.normalize(path.join(path.dirname(file), imported)));
        }
      }
    }

    follow('bin/feedback_service.dart');
    for (final file in built) {
      final steps = _RecordedSteps(
        TrainOutcome(
          isLanded: true,
          message: 'On main',
          files: ['Flutter/workbench/$file'],
        ),
      );
      expect(await _finished(steps), contains('server'), reason: file);
    }
    expect(built, contains('lib/feedback_service/server/feedback_store.dart'));
  });

  test('what did not land goes back with what the train said', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(isLanded: false, message: 'Not shipped: tests fail.'),
    );
    expect(await _finished(steps), ['send back: Not shipped: tests fail.']);
  });

  test('a failed deploy goes back instead of resolving', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(isLanded: true, message: 'On main', jobIds: ['job']),
      failingStep: 'wait',
    );
    expect(await _finished(steps), [
      'note landed',
      'daemon',
      'send back: The factory could not finish this: wait failed',
    ]);
  });

  test('changes of one copy land once and are each resolved', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(isLanded: true, message: 'On main', jobIds: ['job']),
    );
    await ShippedChangeFinisher(
      steps: steps,
      log: (_) {},
    ).finish([_change, _change]);
    expect(steps.done, [
      'note landed',
      'note landed',
      'wait',
      'refresh',
      'daemon',
      'resolve: Fixed.',
      'resolve: Fixed.',
    ]);
  });

  test('an open workout is said in the resolution', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(
        isLanded: true,
        message: 'On main',
        afterAnyWorkout: ['workouts ios'],
      ),
      isWorkoutOpen: true,
    );
    expect(
      (await _finished(steps)).last,
      'resolve: Fixed. Not installed on the iPhone: a workout stayed open.',
    );
  });

  test('a daemon left on the old code is said in the resolution', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(isLanded: true, message: 'On main'),
      isDaemonStuck: true,
    );
    expect(
      (await _finished(steps)).last,
      'resolve: Fixed. The daemon could not be restarted and still runs the '
      'old code.',
    );
  });
}
