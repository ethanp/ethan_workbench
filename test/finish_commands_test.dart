import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/cli/finish_commands.dart';
import 'package:workbench/cli/workbench_package.dart';
import 'package:workbench/finishing/finishing_steps.dart';
import 'package:workbench/finishing/shipped_change.dart';

class _RecordedSteps(final List<String> done) implements FinishingSteps {
  @override
  Future<TrainOutcome> land(List<ShippedChange> changes) async {
    done.add('land ${changes.map((change) => change.feedbackId).join(' ')}');
    return const TrainOutcome(isLanded: true, message: 'On main.');
  }

  @override
  Future<void> noteLandingFinished(ShippedChange change) async {}
  @override
  Future<void> noteLanded(ShippedChange change, TrainOutcome outcome) async {}

  @override
  Future<String?> reasonNotToDeploy() async => null;

  @override
  Future<String?> queueDeploy(
    UnqueuedDeploy deploy, {
    required List<ShippedChange> changes,
  }) async => null;
  @override
  Future<void> noteStall(
    ShippedChange change, {
    required String reason,
  }) async {}
  @override
  Future<void> migrate(ShippedChange change, String migrationPath) async {}
  @override
  Future<void> deployServer() async {}
  @override
  Future<void> deployBankPull() async {}
  @override
  Future<void> waitForDeploys(List<String> jobIds) async {}
  @override
  Future<bool> installWorkoutsOnPhone(List<ShippedChange> changes) async =>
      true;
  @override
  Future<void> refreshRunningApps(List<String> landedFiles) async {}
  @override
  Future<bool> restartDaemonRunning(List<String> landedFiles) async => true;
  @override
  Future<void> resolve(
    ShippedChange change, {
    required String resolution,
  }) async => done.add('resolve ${change.feedbackId}');
  @override
  Future<void> sendBack(
    ShippedChange change, {
    required String reason,
    required String cause,
  }) async => done.add('send back ${change.feedbackId}');
}

Map<String, Object?> _shipped(String id, {bool isLanded = false}) => {
  'id': id,
  'shipment': {
    'apps': <String>[],
    'resolution': 'Done.',
    'changeSummary': 'Done.',
    if (isLanded)
      'landed': const TrainOutcome(
        isLanded: true,
        message: 'On main.',
      ).toJson(),
  },
};

void main() {
  const first = 'aaaaaaaa-first';
  const second = 'bbbbbbbb-second';
  late Directory codeRoot;
  late WorkbenchPackage workbenchPackage;
  late List<String> done;

  setUp(() {
    codeRoot = Directory.systemTemp.createTempSync('finish_commands');
    workbenchPackage = WorkbenchPackage(
      Directory(path.join(codeRoot.path, 'Flutter', 'workbench'))
        ..createSync(recursive: true),
    );
    // Both items were shipped from one copy of the code.
    final copy = Directory(
      path.join(codeRoot.path, '.feedback_copies', 'copy_shared'),
    )..createSync(recursive: true);
    for (final id in [first, second]) {
      Link(path.join(copy.parent.path, id.substring(0, 8)))
          .createSync(copy.path);
    }
    done = [];
  });
  tearDown(() => codeRoot.deleteSync(recursive: true));

  /// A finisher whose feedback service lists what [served] has at that moment.
  Future<void> finish(List<Map<String, Object?>> Function() served) =>
      FinishCommands(
        workbenchPackage: workbenchPackage,
        writeLine: (_) {},
        environment: const {
          'FEEDBACK_URLS': 'http://feedback.test',
          'FEEDBACK_PASSWORD': 'secret',
        },
        httpClient: MockClient(
          (_) async => http.Response(jsonEncode({'feedback': served()}), 200),
        ),
        stepsFor: (_) => _RecordedSteps(done),
      ).finishShippedChanges();

  test(
    'what another finisher resolved meanwhile is not finished again',
    () async {
      var reads = 0;
      await finish(() => reads++ == 0 ? [_shipped(first, isLanded: true)] : []);

      expect(done, isEmpty);
    },
  );

  test('a copy another process is finishing is left to it', () async {
    final lockFile = File(
      path.join(
        workbenchPackage.logDirectory.path,
        'finishing',
        'copy_shared.lock',
      ),
    )..createSync(recursive: true);
    // A lock of this process would not keep this process out.
    final holder = await Process.start('/usr/bin/python3', [
      '-I',
      '-c',
      'import fcntl, sys\n'
          'held = open(sys.argv[1], "a")\n'
          'fcntl.lockf(held, fcntl.LOCK_EX)\n'
          'print("held", flush=True)\n'
          'sys.stdin.read()\n',
      lockFile.path,
    ]);
    addTearDown(holder.kill);
    await holder.stdout.first;

    await finish(() => [_shipped(first, isLanded: true), _shipped(second)]);

    expect(done, isEmpty);
  });

  test('one copy is finished one train at a time', () async {
    await finish(
      () => [
        if (!done.contains('resolve $first')) _shipped(first, isLanded: true),
        if (!done.contains('resolve $second')) _shipped(second),
      ],
    );

    expect(done, ['resolve $first', 'land $second', 'resolve $second']);
  });
}
