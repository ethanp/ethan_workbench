import 'package:path/path.dart' as path;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:http/http.dart' as http;
import 'package:workbench/feedback_service/feedback_service_client.dart';
import 'package:workbench/finishing/finishing_steps.dart';
import 'package:workbench/finishing/mac_finishing_steps.dart';
import 'package:workbench/finishing/shipped_change.dart';
import 'package:workbench/finishing/shipped_change_finisher.dart';

class _RecordedSteps implements FinishingSteps {
  _RecordedSteps(
    this.outcome, {
    this.isWorkoutOpen = false,
    this.isDaemonStuck = false,
    this.failingStep,
    this.interruptedStep,
    this.supersededStep,
    this.holdReason,
    this.cutOffAt,
  });

  final TrainOutcome outcome;
  final bool isWorkoutOpen;
  final bool isDaemonStuck;
  final String? failingStep;
  final String? interruptedStep;
  final String? supersededStep;
  String? holdReason;
  TrainOutcome? noted;
  final String? cutOffAt;
  final List<String> done = [];
  bool isLandingFinished = false;
  final List<String> causes = [];

  Future<void> _step(String step) async {
    if (step == cutOffAt) throw StateError('cut off at $step');
    if (step == failingStep) throw FinishingFailure('$step failed');
    if (step == interruptedStep) throw FinishingInterrupted('$step cut off');
    if (step == supersededStep) throw SupersededShipment('$step is stale');
    done.add(step);
  }

  @override
  Future<TrainOutcome> land(List<ShippedChange> changes) async => outcome;
  @override
  Future<void> noteLandingFinished(ShippedChange change) async =>
      isLandingFinished = true;
  @override
  Future<void> noteLanded(ShippedChange change, TrainOutcome outcome) {
    noted = outcome;
    return _step('note landed');
  }

  @override
  Future<String?> reasonNotToDeploy() async => holdReason;
  @override
  Future<String?> queueDeploy(UnqueuedDeploy deploy) async {
    await _step('queue ${deploy.appId} ${deploy.platform.name}');
    return '${deploy.platform.name} job';
  }

  @override
  Future<void> migrate(ShippedChange change, String migrationPath) =>
      _step('migrate');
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

  @override
  Future<void> noteStall(ShippedChange change, {required String reason}) =>
      _step('stall: $reason');
}

const _change = ShippedChange(
  feedbackId: 'a',
  shipmentId: 'ship',
  apps: ['workbench'],
  resolution: 'Fixed.',
  changeSummary: 'Fixed.',
);

Future<List<String>> _finished(_RecordedSteps steps) async {
  await ShippedChangeFinisher(steps: steps, log: (_) {}).finish([_change]);
  return steps.done;
}

void main() {
  test('a finisher run again does not apply a migration twice', () async {
    final Directory codeRoot = Directory.systemTemp.createTempSync('migrate');
    addTearDown(() => codeRoot.deleteSync(recursive: true));
    File('${codeRoot.path}/Flutter/a/scripts/migrate.sh')
      ..createSync(recursive: true)
      ..writeAsStringSync('echo "\$1" >> applied\n');
    File('${codeRoot.path}/Flutter/a/db/migrations/001.sql')
        .createSync(recursive: true);
    const change = ShippedChange(
      feedbackId: '0a1b2c3d-0000-4000-8000-000000000000',
      apps: [],
      resolution: 'Fixed.',
      changeSummary: 'Fixed.',
    );
    File('${codeRoot.path}/.feedback_copies/copy_0a1b2c3d/.complete')
        .createSync(recursive: true);
    Link('${codeRoot.path}/.feedback_copies/0a1b2c3d')
        .createSync('copy_0a1b2c3d');
    final steps = MacFinishingSteps(
      codeRoot: codeRoot.path,
      feedbackService: FeedbackServiceClient.fromEnvironment(const {
        'FEEDBACK_URLS': 'http://localhost',
        'FEEDBACK_PASSWORD': 'unused',
      }, http.Client()),
      log: (_) {},
    );

    await steps.migrate(change, 'Flutter/a/db/migrations/001.sql');
    await steps.migrate(change, 'Flutter/a/db/migrations/001.sql');
    // One a later commit dropped is passed over.
    await steps.migrate(change, 'Flutter/a/db/migrations/002.sql');

    expect(
      File('${codeRoot.path}/Flutter/a/applied').readAsStringSync(),
      'migrations/001.sql\n',
    );
  });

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

  test('what a finisher cut off before recording the landing left is finished '
      'by the next', () async {
    const outcome = TrainOutcome(
      isLanded: true,
      message: 'On main.',
      files: ['Flutter/a/db/migrations/001.sql'],
      jobIds: ['1'],
    );
    final cutOff = _RecordedSteps(outcome, cutOffAt: 'note landed');
    await expectLater(_finished(cutOff), throwsStateError);
    expect(cutOff.done, isEmpty);
    expect(cutOff.isLandingFinished, isFalse);
    // Nothing on the item says it landed, so the next one asks the train again.
    final next = _RecordedSteps(outcome);
    expect(await _finished(next), [
      'note landed',
      'migrate',
      'wait',
      'refresh',
      'daemon',
      'resolve: Fixed.',
    ]);
    expect(next.isLandingFinished, isTrue);
  });

  test('a change sent back after landing is still owed', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(isLanded: true, message: 'On main.', jobIds: ['1']),
      failingStep: 'wait',
    );
    await _finished(steps);
    expect(steps.isLandingFinished, isFalse);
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

  test('the factory failing keeps the change shipped', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(isLanded: true, message: 'On main', jobIds: ['job']),
      interruptedStep: 'wait',
    );
    expect(await _finished(steps), [
      'note landed',
      'daemon',
      'stall: wait cut off',
    ]);
  });

  test('a deploy the train could not queue is queued, not sent back', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(
        isLanded: true,
        message: 'On main',
        notQueued: [
          UnqueuedDeploy(appId: 'books', platform: DeployPlatform.macos),
        ],
      ),
    );
    expect(await _finished(steps), [
      'note landed',
      'queue books macos',
      'note landed',
      'wait',
      'refresh',
      'daemon',
      'resolve: Fixed.',
    ]);
  });

  test('what a newer ship replaced is still installed, not reported', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(isLanded: true, message: 'On main', jobIds: ['job']),
      supersededStep: 'note landed',
    );
    expect(await _finished(steps), [
      'wait',
      'refresh',
      'daemon',
      'resolve: Fixed.',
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

  const unqueued = TrainOutcome(
    isLanded: true,
    message: 'On main',
    notQueued: [
      UnqueuedDeploy(appId: 'workbench', platform: DeployPlatform.macos),
    ],
  );

  test('a held factory leaves the deploys pending, then queues them', () async {
    final steps = _RecordedSteps(unqueued, holdReason: 'Paused.');
    expect(await _finished(steps), ['note landed']);

    // The next pass reads what was noted, by way of the service.
    steps
      ..holdReason = null
      ..done.clear();
    await ShippedChangeFinisher(steps: steps, log: (_) {}).finish([
      ShippedChange(
        feedbackId: 'a',
        apps: const ['workbench'],
        resolution: 'Fixed.',
        changeSummary: 'Fixed.',
        landed: TrainOutcome.fromJson(steps.noted!.toJson()),
      ),
    ]);
    expect(steps.done, [
      'queue workbench macos',
      'note landed',
      'wait',
      'refresh',
      'daemon',
      'resolve: Fixed.',
    ]);
    expect(steps.noted!.notQueued, isEmpty);
    expect(steps.noted!.jobIds, ['macos job']);
  });

  test('a deploy refused while nothing holds the factory is retried', () async {
    final steps = _RecordedSteps(
      unqueued,
      interruptedStep: 'queue workbench macos',
    );
    expect(await _finished(steps), [
      'note landed',
      'note landed',
      'daemon',
      'stall: These deploys could not be queued: workbench macos '
          '(queue workbench macos cut off).',
    ]);
  });

  test('a held factory leaves the Workouts iPhone install pending', () async {
    final steps = _RecordedSteps(
      const TrainOutcome(
        isLanded: true,
        message: 'On main',
        afterAnyWorkout: ['workouts ios'],
      ),
      holdReason: 'Paused.',
    );
    expect(await _finished(steps), ['note landed']);
  });
}
