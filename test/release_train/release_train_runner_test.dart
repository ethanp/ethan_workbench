import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback_service/feedback_service_client.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/finishing/shipped_change.dart';
import 'package:workbench/release_train/mac_load.dart';
import 'package:workbench/release_train/affected_checks.dart';
import 'package:workbench/release_train/check_failure.dart';
import 'package:workbench/release_train/check_runner.dart';
import 'package:workbench/release_train/exclusive_file_lock.dart';
import 'package:workbench/release_train/feedback_copies.dart';
import 'package:workbench/release_train/owed_server_steps.dart';
import 'package:workbench/release_train/flaky_tests.dart';
import 'package:workbench/release_train/mac_train_steps.dart';
import 'package:workbench/release_train/release_train_runner.dart';
import 'package:workbench/release_train/train_queue.dart';
import 'package:workbench/release_train/train_check.dart';

import '../support/git_workspace.dart';

const first = '0a1b2c3d-0000-4000-8000-000000000000';
const second = '1a1b2c3d-0000-4000-8000-000000000000';
const train = '.feedback_copies/.release_train';
const staging = '.feedback_copies/copy_00000000/Flutter/app';

const failingAppTest = FailedRun(
  failedFiles: ['test/app_test.dart'],
  failures: [
    CheckFailure(
      name: 'opens',
      file: 'test/app_test.dart',
      error: 'Bad state: boom',
      stack: 'test/app_test.dart 3:5  main',
      printed: '',
    ),
  ],
  output: 'the whole output',
);

/// What a check answers when it fails and names nothing.
const unnamedFailure = FailedRun();

const calmMac = MacLoad(oneMinute: 2, cores: 8, memoryPressure: 1);

/// A test check's run that ran out of time.
FailedRun timedOut({required bool isOnOverloadedMac}) => FailedRun(
  failures: const [
    CheckFailure(
      name: 'opens',
      file: 'test/app_test.dart',
      error: 'TimeoutException after 0:00:30.000000: Test timed out',
    ),
  ],
  isOnOverloadedMac: isOnOverloadedMac,
);

late GitWorkspace workspace;
late FeedbackCopies copies;
late List<String> deployed;
late List<TrainCheckKind> checked;
late List<FlakyTest> filed;
late List<String> failedSuites;
late List<String> said;
late Set<String> urgentIds;

/// Fails the test check while any file in the app says "broken".
FailedRun? readingTheApp(TrainCheck check, String folder) {
  checked.add(check.kind);
  if (check.kind != TrainCheckKind.test) return null;
  final Directory app = Directory('$folder/Flutter/app');
  final ProcessResult tracked = Process.runSync('git', [
    '-C',
    app.path,
    'ls-files',
  ]);
  final bool isBroken = (tracked.stdout as String)
      .trim()
      .split('\n')
      .any(
        (file) =>
            File('${app.path}/$file').readAsStringSync().contains('broken'),
      );
  return isBroken ? unnamedFailure : null;
}

ReleaseTrainRunner runner({
  Future<FailedRun?> Function(TrainCheck check, String folder)? runCheck,
  Future<void> Function()? beforeEachCheck,
  Future<String?> Function(String appId, String platform)? deploy,
  Future<void> Function(List<FlakyTest> tests)? fileFlakyTests,
  FailedBeforeRerun? Function(TrainCheck check)? passedAlone,
  void Function(String line)? writeLine,
  MacLoad Function()? macLoad,
  Future<bool> Function(String folder)? resolveDependencies,
  Future<void> Function(String folder, List<String> files)? formatDartFiles,
}) => ReleaseTrainRunner(
  copies,
  runCheck: (check, folder, {progressFile, onFailedBeforeRerun}) async {
    await beforeEachCheck?.call();
    if (passedAlone?.call(check) case final FailedBeforeRerun run) {
      onFailedBeforeRerun?.call(run);
    }
    if (runCheck != null) return runCheck(check, folder);
    return readingTheApp(check, folder);
  },
  resolveDependencies: resolveDependencies ?? (folder) async => true,
  formatDartFiles: formatDartFiles ?? (folder, files) async {},
  deploy:
      deploy ??
      (appId, platform) async {
        deployed.add('$appId $platform');
        return null;
      },
  fileFlakyTests: fileFlakyTests ?? (tests) async => filed.addAll(tests),
  fileFailedSuite: ({required heading, required app, required message}) async =>
      failedSuites.add(message),
  holdReason: () async => null,
  urgentFeedbackIds: () async => urgentIds,
  writeLine: writeLine ?? said.add,
  // Not this Mac's, which may be busy.
  macLoad: macLoad ?? () => calmMac,
  easeCheckEvery: const Duration(milliseconds: 1),
  retryAfter: const Duration(milliseconds: 20),
);

String inCopy(String id, String file) =>
    '.feedback_copies/${id.substring(0, 8)}/$file';

/// Commits [text] to the app file in the copy of [id].
Future<void> commitInCopy(String id, String file, String text) async {
  await copies.make(id);
  workspace.write(inCopy(id, 'Flutter/app/$file'), text);
  workspace.commit(inCopy(id, 'Flutter/app'), file);
}

void breakMain() {
  workspace.write('Flutter/app/b.txt', 'broken\n');
  workspace.commit('Flutter/app', 'broke main');
}

Future<void> queued(String id) async {
  while (!workspace.exists('$train/queue/copy_${id.substring(0, 8)}.json')) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Holds the train's lock until all have queued, so that one train takes them
/// in that order.
Future<List<TrainOutcome>> shippedInOneTrain(
  List<String> ids, {
  Future<String?> Function(String appId, String platform)? deploy,
  Map<String, List<String>> apps = const {},
}) async {
  Directory(workspace.at('$train/queue')).createSync(recursive: true);
  final lock = await ExclusiveFileLock.take(workspace.at('$train/lock'));
  final shipped = <Future<TrainOutcome>>[];
  for (final id in ids) {
    shipped.add(runner(deploy: deploy).ship(id, apps: apps[id] ?? const []));
    await queued(id);
  }
  await lock.release();
  return Future.wait(shipped);
}

List<String> keptRecords() => [
  for (final name in workspace.names('$train/failed_checks'))
    workspace.read('$train/failed_checks/$name'),
];

Future<String> landedHead(String id) async =>
    (((await copies.landedChanges(id, since: '2000'))!['commits']! as List).last
            as Map)['head']
        as String;

void main() {
  // The two repos every test starts from, made by git once and then copied.
  final template = GitWorkspace();
  setUpAll(() {
    template.repo('Flutter/app', {
      'pubspec.yaml': 'dependencies:\n  shared:\n    path: ../shared\n',
      'a.txt': 'one\n',
      'b.txt': 'one\n',
      'test/app_test.dart': '',
      'macos/keep': '',
      'ios/keep': '',
    });
    template.repo('Flutter/shared', {
      'pubspec.yaml': 'name: shared\n',
      'shared.txt': 'one\n',
    });
  });
  tearDownAll(template.delete);

  setUp(() {
    workspace = GitWorkspace()..copyFrom(template);
    copies = FeedbackCopies(workspace.root);
    deployed = [];
    checked = [];
    filed = [];
    failedSuites = [];
    said = [];
    urgentIds = {};
  });
  tearDown(() => workspace.delete());

  test('the Dart files a rider changes land formatted, in its own '
      'commit', () async {
    await copies.make(first);
    // Real `dart format`, so that what lands is what it would leave alone.
    workspace.write(
      inCopy(first, 'Flutter/app/lib/new.dart'),
      'void  main( ) {}\n',
    );
    workspace.commit(inCopy(first, 'Flutter/app'), 'unformatted');
    final String before = workspace.git('Flutter/app', ['rev-parse', 'HEAD']);

    final outcome = await runner(
      formatDartFiles: CheckRunner(workspace.root).formatDartFiles,
    ).ship(first);

    expect(outcome.isLanded, isTrue);
    expect(workspace.read('Flutter/app/lib/new.dart'), 'void main() {}\n');
    expect(
      workspace.git('Flutter/app', ['log', '--format=%s', '$before..HEAD']),
      'unformatted',
    );
    await copies.check(first);
  });

  test('everything queued is checked once, landed together and deployed '
      'once', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    await commitInCopy(second, 'b.txt', 'second\n');
    Future<String?> queueJob(String appId, String platform) async {
      deployed.add('$appId $platform');
      return 'job-$appId-$platform';
    }

    final outcomes = await Future.wait([
      runner(deploy: queueJob).ship(first),
      runner(deploy: queueJob).ship(second),
    ]);
    expect(outcomes.map((outcome) => outcome.isLanded), [true, true]);
    expect(workspace.read('Flutter/app/a.txt'), 'first\n');
    expect(workspace.read('Flutter/app/b.txt'), 'second\n');
    await copies.check(first);
    await copies.check(second);
    // One or two trains, by which got the lock first; never a rebase by hand.
    expect(
      checked.where((kind) => kind == TrainCheckKind.test).length,
      lessThanOrEqualTo(2),
    );
    expect(deployed, containsAll(['app macos', 'app ios']));
    // What the Factory's timeline threads each install to its train by.
    expect([
      for (final line
          in workspace.read('$train/timings.jsonl').trim().split('\n'))
        ...?(jsonDecode(line) as Map)['deploys'] as List?,
    ], containsAll(['job-app-macos', 'job-app-ios']));
    expect(
      (await copies.landedChanges(first, since: '2000'))!['commitCount'],
      1,
    );
  });

  test('a later train checks against the real data exported since the last '
      'one', () async {
    workspace.write('Flutter/app/.gitignore', '.real_data/\n');
    workspace.commit('Flutter/app', 'ignore real data');
    workspace.write('Flutter/app/.real_data/check_ins.json', 'old shape');
    final snapshotsChecked = <String>[];
    ReleaseTrainRunner readingSnapshot() => runner(
      runCheck: (check, folder) async {
        if (check.kind == TrainCheckKind.test) {
          snapshotsChecked.add(
            File('$folder/Flutter/app/.real_data/check_ins.json')
                .readAsStringSync(),
          );
        }
        return null;
      },
    );
    await commitInCopy(first, 'a.txt', 'first\n');
    await readingSnapshot().ship(first);
    workspace.write('Flutter/app/.real_data/check_ins.json', 'migrated');
    await commitInCopy(second, 'b.txt', 'second\n');
    await readingSnapshot().ship(second);
    expect(snapshotsChecked, ['old shape', 'migrated']);
  });

  test('an app with a landed migration is held before its deploy is queued, '
      'and one without is not', () async {
    const migration = 'db/migrations/002_add.sql';
    final owedServerSteps = OwedServerSteps(workspace.root);
    final heldWhenQueued = <String?>[];
    ReleaseTrainRunner noting() => runner(
      deploy: (appId, platform) async {
        heldWhenQueued.add(owedServerSteps.holding(appId));
        return null;
      },
    );
    await commitInCopy(second, 'b.txt', 'second\n');
    await noting().ship(second);
    expect(heldWhenQueued, [null, null]);

    heldWhenQueued.clear();
    await copies.make(first);
    Directory(workspace.at(inCopy(first, 'Flutter/app/db/migrations')))
        .createSync(recursive: true);
    workspace.write(inCopy(first, 'Flutter/app/$migration'), 'alter table');
    workspace.commit(inCopy(first, 'Flutter/app'), 'migration');
    await noting().ship(first);
    expect(heldWhenQueued, [
      'Flutter/app/$migration',
      'Flutter/app/$migration',
    ]);
  });

  test('an urgent item takes the next train alone, and the rest the one '
      'after', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    await commitInCopy(second, 'b.txt', 'second\n');
    urgentIds = {second};
    await shippedInOneTrain([first, second]);
    expect(workspace.read('Flutter/app/a.txt'), 'first\n');
    expect(workspace.read('Flutter/app/b.txt'), 'second\n');
    expect(said.where((line) => line.startsWith('Shipping ')), [
      'Shipping copy_${second.substring(0, 8)}',
      'Shipping copy_${first.substring(0, 8)}',
    ]);
  });

  test('the item that breaks the tests goes back, and the rest ship', () async {
    await commitInCopy(first, 'a.txt', 'broken\n');
    await commitInCopy(second, 'b.txt', 'fine\n');
    final outcomes = await Future.wait([
      runner().ship(first),
      runner().ship(second),
    ]);
    expect(outcomes.map((outcome) => outcome.isLanded), [false, true]);
    expect(
      outcomes.first.message,
      contains('flutter test in Flutter/app fails'),
    );
    expect(workspace.read('Flutter/app/a.txt'), 'one\n');
    expect(workspace.read('Flutter/app/b.txt'), 'fine\n');
  });

  test('nothing ships past a failing main: one is sent to fix it and the rest '
      'wait', () async {
    breakMain();
    await commitInCopy(first, 'a.txt', 'first\n');
    final TrainOutcome told = await runner().ship(first);
    expect(told.isLanded, isFalse);
    expect(told.message, contains('fails on main itself'));

    await commitInCopy(second, 'c.txt', 'second\n');
    bool hasAnswered = false;
    final Future<TrainOutcome> waiting = runner()
        .ship(second)
        .whenComplete(() => hasAnswered = true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(hasAnswered, isFalse);
    expect(workspace.exists('Flutter/app/c.txt'), isFalse);

    await commitInCopy(first, 'b.txt', 'mended\n');
    expect((await runner().ship(first)).isLanded, isTrue);
    expect((await waiting).isLanded, isTrue);
    expect(workspace.read('Flutter/app/c.txt'), 'second\n');
  });

  test('a fix for main does not let another rider break it again', () async {
    breakMain();
    await commitInCopy(first, 'b.txt', 'mended\n');
    await commitInCopy(second, 'c.txt', 'broken\n');
    // Both in one train, the breaking one first, where it hides the fix.
    final outcomes = await shippedInOneTrain([second, first]);
    expect(outcomes.map((outcome) => outcome.isLanded), [false, true]);
    expect(workspace.exists('Flutter/app/c.txt'), isFalse);
  });

  test('a fix that joins while main is found broken ships without '
      'waiting', () async {
    breakMain();
    await commitInCopy(first, 'b.txt', 'mended\n');
    await commitInCopy(second, 'c.txt', 'second\n');
    Future<TrainOutcome>? fix;
    final TrainOutcome told = await runner(
      beforeEachCheck: () async {
        if (fix != null) return;
        fix = runner().ship(first);
        await queued(first);
      },
    ).ship(second);
    expect(told.message, contains('fails on main itself'));
    expect((await fix!).isLanded, isTrue);
  });

  test('a check that passes when tried again records the commits that '
      'landed', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    int runs = 0;
    final outcome = await runner(
      runCheck: (check, folder) async {
        runs += 1;
        // Into the next second of git's clock, so that a commit picked again
        // gets another id.
        await Future<void>.delayed(
          Duration(milliseconds: 1001 - DateTime.now().millisecond),
        );
        return runs > 1 ? readingTheApp(check, folder) : unnamedFailure;
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(
      await landedHead(first),
      workspace.git('Flutter/app', ['rev-parse', 'HEAD']),
    );
  });

  test('what already passed is not checked again after a check fails only '
      'once', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    bool hasFailed = false;
    final outcome = await runner(
      runCheck: (check, folder) async {
        final FailedRun? failed = readingTheApp(check, folder);
        if (check.kind != TrainCheckKind.test || hasFailed) return failed;
        hasFailed = true;
        return unnamedFailure;
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(checked.where((kind) => kind == TrainCheckKind.analyze).length, 1);
  });

  test('what a check writes does not ship, or hold the train', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    final outcome = await runner(
      beforeEachCheck: () async {
        workspace.write('$staging/b.txt', 'scribbled\n');
        workspace.write('$staging/stray.txt', 'stray\n');
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(workspace.read('Flutter/app/b.txt'), 'one\n');
    expect(workspace.exists('Flutter/app/stray.txt'), isFalse);
  });

  test('an item that conflicts goes back, and main moving during checks is '
      'checked again', () async {
    await commitInCopy(first, 'a.txt', 'mine\n');
    workspace.write('Flutter/app/a.txt', 'theirs\n');
    workspace.commit('Flutter/app', 'theirs');
    expect(
      (await runner().ship(first)).message,
      contains('conflicts in Flutter/app'),
    );

    await commitInCopy(second, 'b.txt', 'second\n');
    bool hasMoved = false;
    final outcome = await runner(
      beforeEachCheck: () async {
        if (hasMoved) return;
        hasMoved = true;
        workspace.write('Flutter/app/other.txt', 'meanwhile\n');
        workspace.commit('Flutter/app', 'meanwhile');
      },
    ).ship(second);
    expect(outcome.isLanded, isTrue);
    expect(workspace.read('Flutter/app/other.txt'), 'meanwhile\n');
    expect(workspace.read('Flutter/app/b.txt'), 'second\n');
  });

  test('a failed check is tried again on the files that failed, not as a '
      'whole', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    final runs = <List<String>?>[];
    final outcome = await runner(
      runCheck: (check, folder) async {
        if (check.kind != TrainCheckKind.test) return null;
        runs.add(check.files);
        return runs.length > 1 ? null : failingAppTest;
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    // Main alone, then with the rider. Its pass stands for the whole check.
    expect(runs, [
      null,
      ['test/app_test.dart'],
      ['test/app_test.dart'],
    ]);
    expect(
      [for (final test in filed) '${test.app}: ${test.heading}'],
      ['app: Flaky test: Flutter/app/test/app_test.dart: opens'],
    );
  });

  test('a test that a rider breaks is not filed as flaky', () async {
    await commitInCopy(first, 'a.txt', 'broken\n');
    final outcome = await runner(
      runCheck: (check, folder) async =>
          readingTheApp(check, folder) == null ? null : failingAppTest,
    ).ship(first);
    expect(outcome.isLanded, isFalse);
    expect(filed, isEmpty);
  });

  test('a test that runs out of time on an overloaded Mac is run again, and '
      'is neither held against the rider nor filed as flaky', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    bool hasFailed = false;
    final outcome = await runner(
      runCheck: (check, folder) async {
        if (check.kind != TrainCheckKind.test || hasFailed) return null;
        hasFailed = true;
        return timedOut(isOnOverloadedMac: true);
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(filed, isEmpty);
    expect(said, anyElement(contains('once the Mac eases')));
    // It passed in the end, and what it failed with can still be read.
    expect(
      Directory(workspace.at('$train/failed_checks'))
          .listSync()
          .whereType<File>()
          .single
          .readAsStringSync(),
      contains('It then ran again.'),
    );
  });

  test('a rider whose tests run out of time on an overloaded Mac waits for '
      'a later train instead of being sent back', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    int testRuns = 0;
    final outcome = await runner(
      runCheck: (check, folder) async {
        if (check.kind != TrainCheckKind.test) return null;
        testRuns += 1;
        return testRuns > 4 ? null : timedOut(isOnOverloadedMac: true);
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(said, anyElement(contains('Not judged')));
    expect(filed, isEmpty);
  });

  test('a test that runs out of time on every train is sent back in the end, '
      'however busy the Mac', () async {
    await commitInCopy(first, 'a.txt', 'broken\n');
    final outcome = await runner(
      runCheck: (check, folder) async => readingTheApp(check, folder) == null
          ? null
          : timedOut(isOnOverloadedMac: true),
    ).ship(first);
    expect(outcome.isLanded, isFalse);
  });

  test('a flaky test the service did not take is filed by the next train, with '
      'its output', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    bool hasFailed = false;
    final outcome = await runner(
      fileFlakyTests: (tests) async => throw const SocketException('offline'),
      runCheck: (check, folder) async {
        if (check.kind != TrainCheckKind.test || hasFailed) return null;
        hasFailed = true;
        return const FailedRun(output: 'Timed out\n');
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(filed, isEmpty);

    await commitInCopy(second, 'b.txt', 'second\n');
    expect((await runner().ship(second)).isLanded, isTrue);
    expect(
      filed.single.details,
      matches(r'^Failed, then passed [\s\S]*\nTimed out\nAll of it: '),
    );
    expect(filed.single.heading, 'Flaky check: flutter test in Flutter/app');
  });

  test('a file that failed bundled and passed alone lands its rider and is '
      'filed with what it said', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    final outcome = await runner(
      passedAlone: (check) => check.kind == TrainCheckKind.test
          ? const FailedBeforeRerun(
              bundledFiles: ['test/app_test.dart'],
              failures: [
                CheckFailure(
                  name: 'opens',
                  file: 'test/app_test.dart',
                  error: 'Expected: one widget',
                  printed: 'mock handler still set',
                ),
              ],
              output: 'whole bundled output',
            )
          : null,
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    final FlakyTest test = filed.first;
    expect(test.heading, 'Bundling flake: Flutter/app/test/app_test.dart');
    expect(
      test.details,
      allOf(
        contains('opens (test/app_test.dart)'),
        contains('Expected: one widget'),
        contains('mock handler still set'),
      ),
    );
    final String keptFile = test.details.split('All of it: ').last;
    expect(File(keptFile).readAsStringSync(), contains('whole bundled output'));
  });

  test('what failed before a rerun is kept when none of it is called flaky, as '
      'on an overloaded Mac', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    final outcome = await runner(
      passedAlone: (check) => check.kind == TrainCheckKind.test
          ? const FailedBeforeRerun(output: 'whole bundled output')
          : null,
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(filed, isEmpty);
    expect(
      Directory(workspace.at('$train/failed_checks'))
          .listSync()
          .whereType<File>()
          .single
          .readAsStringSync(),
      contains('whole bundled output'),
    );
  });

  test('the test files to run again are those the failures name, unless one '
      'names none', () {
    final String folder = workspace.at('Flutter/app');
    workspace.write('Flutter/app/test/a_test.dart', '');
    workspace.write('Flutter/app/b.test.mjs', '');
    List<String> files(List<String?> named) => CheckRunner.failedTestFiles([
      for (final file in named)
        CheckFailure(name: 'a', file: file, error: '', stack: '', printed: ''),
    ], folder);
    expect(files(['test/a_test.dart', 'test/a_test.dart']), [
      'test/a_test.dart',
    ]);
    expect(files(['test/a_test.dart', null]), isEmpty);
    expect(files(['b.test.mjs']), ['b.test.mjs']);
  });

  test('a failed node check says which test failed, where and why', () async {
    workspace.write(
      'scripts/adds.test.mjs',
      "import assert from 'node:assert';\nimport test from 'node:test';\n"
          "test('adds a shelf', () => assert.fail('no room left'));\n",
    );
    final FailedRun failed = (await CheckRunner(workspace.root).run(
      const TrainCheck(
        kind: TrainCheckKind.node,
        folder: 'scripts',
        label: 'node --test in scripts',
      ),
      workspace.root,
    ))!;
    expect(failed.failedFiles, ['adds.test.mjs']);
    expect(failed.failures.first.name, 'adds a shelf');
    expect(
      failed.failures.first.error,
      matches(r'no room left[\s\S]*adds\.test\.mjs:3'),
    );
  });

  test('a rider sent back is told the failing test, and the whole run is '
      'kept', () async {
    await commitInCopy(first, 'a.txt', 'broken\n');
    final outcome = await runner(
      runCheck: (check, folder) async =>
          readingTheApp(check, folder) == null ? null : failingAppTest,
    ).ship(first);
    expect(outcome.isLanded, isFalse);
    expect(
      outcome.message,
      matches(
        r'opens \(test/app_test\.dart\)\n  Bad state: boom\n  test/app_test\.dart 3:5[\s\S]*All of it: ',
      ),
    );
    expect(
      keptRecords().any(
        (record) =>
            record.contains('Bad state: boom') &&
            record.contains('the whole output'),
      ),
      isTrue,
    );
  });

  test('a check that passes on rerun still leaves what failed, and the riders '
      'are told', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    bool hasFailed = false;
    final outcome = await runner(
      runCheck: (check, folder) async {
        if (check.kind != TrainCheckKind.test || hasFailed) return null;
        hasFailed = true;
        return failingAppTest;
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(
      outcome.message,
      matches(
        r'then passed on rerun:\nflutter test in Flutter/app\nopens \(test/app_test\.dart\)',
      ),
    );
    expect(
      keptRecords().first,
      matches(r'Bad state: boom[\s\S]*It then passed on rerun'),
    );
  });

  test('a conflict with a rider ahead waits for it, and goes back only once '
      'that one lands', () async {
    await commitInCopy(first, 'a.txt', 'mine\n');
    await commitInCopy(second, 'a.txt', 'theirs\n');
    final outcomes = await shippedInOneTrain([first, second]);
    expect(outcomes.first.isLanded, isTrue);
    expect(outcomes.last.message, contains('conflicts in Flutter/app'));
  });

  test('a conflict with a rider that is sent back ships on the next '
      'train', () async {
    await commitInCopy(first, 'a.txt', 'broken\n');
    await commitInCopy(second, 'a.txt', 'fine\n');
    final outcomes = await shippedInOneTrain([first, second]);
    expect(outcomes.map((outcome) => outcome.isLanded), [false, true]);
    expect(workspace.read('Flutter/app/a.txt'), 'fine\n');
  });

  test('unfinished edits to its files hold a rider, in its place and without '
      'trains, until they are gone', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    workspace.write('Flutter/app/a.txt', 'someone at work\n');
    final firstLine = Completer<void>();
    bool hasAnswered = false;
    final Future<TrainOutcome> waiting = runner(
      writeLine: (line) {
        said.add(line);
        if (!firstLine.isCompleted) firstLine.complete();
      },
    ).ship(first).whenComplete(() => hasAnswered = true);
    await firstLine.future;
    expect(hasAnswered, isFalse);
    expect(checked, isEmpty);
    expect(said, [
      'copy_0a1b2c3d: Waiting for the unfinished edits in Flutter/app to be committed: a.txt.',
    ]);
    workspace.git('Flutter/app', ['checkout', '-q', 'a.txt']);
    expect((await waiting).isLanded, isTrue);
  });

  test('edits begun during the checks hold the rider rather than send it '
      'back', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    bool hasEdited = false;
    bool hasWaited = false;
    final outcome = await runner(
      writeLine: (line) {
        if (hasWaited || !line.contains('unfinished edits')) return;
        hasWaited = true;
        workspace.git('Flutter/app', ['checkout', '-q', 'a.txt']);
      },
      beforeEachCheck: () async {
        if (hasEdited) return;
        hasEdited = true;
        workspace.write('Flutter/app/a.txt', 'someone at work\n');
      },
    ).ship(first);
    expect(hasWaited, isTrue);
    expect(outcome.isLanded, isTrue);
  });

  test('after main moves, only what reads the moved code is checked '
      'again', () async {
    workspace.repo('Flutter/other', {
      'pubspec.yaml': 'name: other\n',
      'mine.txt': 'one\n',
    });
    await copies.make(first);
    for (final (package, file) in [
      ('Flutter/app', 'a.txt'),
      ('Flutter/other', 'mine.txt'),
    ]) {
      workspace.write(inCopy(first, '$package/$file'), 'two\n');
      workspace.commit(inCopy(first, package), file);
    }
    final labels = <String>[];
    bool hasMoved = false;
    final outcome = await runner(
      runCheck: (check, folder) async {
        labels.add(check.label);
        if (!hasMoved) {
          hasMoved = true;
          workspace.write('Flutter/other/theirs.txt', 'meanwhile\n');
          workspace.commit('Flutter/other', 'meanwhile');
        }
        return null;
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    int timesChecked(String label) =>
        labels.where((checkedLabel) => checkedLabel == label).length;
    expect(timesChecked('flutter analyze in Flutter/app'), 1);
    expect(timesChecked('flutter test in Flutter/app'), 1);
    expect(timesChecked('flutter analyze in Flutter/other'), 2);
  });

  test('an app under a changed shared package is not deployed unless asked '
      'for', () async {
    await copies.make(first);
    workspace.write(inCopy(first, 'Flutter/shared/shared.txt'), 'two\n');
    workspace.commit(inCopy(first, 'Flutter/shared'), 'shared');
    expect((await runner().ship(first)).isLanded, isTrue);
    expect(deployed, isEmpty);
    await runner().ship(first, apps: ['app']);
    expect(deployed, ['app macos', 'app ios']);
  });

  test('shipping again queues the app asked for, though nothing is left to '
      'land', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    await runner().ship(first, apps: ['app']);
    deployed = [];
    final again = await runner().ship(first, apps: ['app']);
    expect(
      again.message,
      'On main: nothing new. Queued to deploy: app macos, app ios.',
    );
    expect(deployed, ['app macos', 'app ios']);
  });

  group('a change that landed and was not finished', () {
    const migration = 'Flutter/app/db/migrations/001_new_column.sql';

    Future<void> commitMigration() async {
      await copies.make(first);
      workspace.write(inCopy(first, migration), 'alter table a;\n');
      workspace.commit(inCopy(first, 'Flutter/app'), 'db');
    }

    test('is answered the same when shipped again, as after a finisher cut '
        'off before recording it', () async {
      await commitMigration();
      final landed = await runner().ship(first);
      deployed = [];
      final again = await runner().ship(first);
      expect(again.files, [migration]);
      expect(again.files, landed.files);
      expect(deployed, ['app macos', 'app ios']);
    });

    test('is still owed when the train was cut off once main had '
        'moved', () async {
      await commitMigration();
      await expectLater(
        runner(deploy: (appId, platform) => throw StateError('killed'))
            .ship(first),
        throwsStateError,
      );
      final again = await runner().ship(first);
      expect(again.files, [migration]);
      expect(deployed, ['app macos', 'app ios']);
    });

    test('is owed no longer once finished, and a migration that ran is not '
        'owed again', () async {
      await commitMigration();
      await runner().ship(first);
      final train = runner();
      train.owedLandings.noteMigrated('copy_0a1b2c3d', migration);
      expect(train.owedLandings.isMigrated('copy_0a1b2c3d', migration), isTrue);
      expect((await train.ship(first)).files, isEmpty);
      await commitInCopy(first, 'a.txt', 'second\n');
      await train.ship(first);
      train.owedLandings.settle('copy_0a1b2c3d');
      expect(train.owedLandings.isMigrated('copy_0a1b2c3d', migration), isTrue);
      deployed = [];
      expect((await train.ship(first)).files, isEmpty);
      expect(deployed, isEmpty);
    });
  });

  test('the answer to a ship says how to wait for the deploys it '
      'queued', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    final outcome = await runner(
      deploy: (appId, platform) async => 'job-$platform',
    ).ship(first);
    expect(
      outcome.message,
      contains('scripts/workbench wait job-macos job-ios`'),
    );
  });

  group('two items on one train', () {
    setUp(() {
      for (final app in ['other', 'workouts']) {
        workspace.repo('Flutter/$app', {
          'pubspec.yaml': 'dependencies:\n  shared:\n    path: ../shared\n',
          'lib/main.dart': 'one\n',
          'ios/keep': '',
        });
      }
    });

    Future<void> commitTo(String id, String repo, String file) async {
      await copies.make(id);
      workspace.write(inCopy(id, 'Flutter/$repo/$file'), 'two\n');
      workspace.commit(inCopy(id, 'Flutter/$repo'), 'changed $file');
    }

    Future<String> jobFor(String appId, String platform) async {
      deployed.add('$appId $platform');
      return '$appId-$platform';
    }

    test('each waits only for the apps it reaches', () async {
      await commitTo(first, 'app', 'a.txt');
      await commitTo(second, 'other', 'lib/main.dart');
      final outcomes = await shippedInOneTrain([first, second], deploy: jobFor);
      expect(outcomes[0].jobIds, ['app-macos', 'app-ios']);
      expect(outcomes[1].jobIds, ['other-ios']);
      expect(outcomes[1].message, isNot(contains('app ')));
    });

    test('one app both reach is deployed once, and both wait for it', () async {
      await commitTo(first, 'app', 'a.txt');
      await commitTo(second, 'app', 'b.txt');
      final outcomes = await shippedInOneTrain([first, second], deploy: jobFor);
      expect(deployed, ['app macos', 'app ios']);
      expect(outcomes.map((outcome) => outcome.jobIds), [
        ['app-macos', 'app-ios'],
        ['app-macos', 'app-ios'],
      ]);
    });

    test("a deploy that could not be queued is only its own item's", () async {
      await commitTo(first, 'app', 'a.txt');
      await commitTo(second, 'other', 'lib/main.dart');
      final outcomes = await shippedInOneTrain(
        [first, second],
        deploy: (appId, platform) async => appId == 'other'
            ? throw const FormatException('refused')
            : await jobFor(appId, platform),
      );
      expect(outcomes[0].notQueued, isEmpty);
      expect(outcomes[1].notQueued, const [
        UnqueuedDeploy(appId: 'other', platform: DeployPlatform.ios),
      ]);
      expect(
        outcomes[1].message,
        contains('Not queued yet: other ios (FormatException: refused).'),
      );
      expect(outcomes[1].jobIds, isEmpty);
    });

    test('an open workout holds only the item that reaches Workouts', () async {
      await commitTo(first, 'app', 'a.txt');
      await commitTo(second, 'workouts', 'lib/main.dart');
      final outcomes = await shippedInOneTrain([first, second]);
      expect(outcomes[0].afterAnyWorkout, isEmpty);
      expect(outcomes[1].afterAnyWorkout, ['workouts ios']);
    });

    test('a shared package change waits for the apps asked for, not those of '
        'another item', () async {
      await commitTo(first, 'shared', 'shared.txt');
      await commitTo(second, 'other', 'lib/main.dart');
      final outcomes = await shippedInOneTrain(
        [first, second],
        deploy: jobFor,
        apps: {
          first: ['app', 'other'],
        },
      );
      expect(outcomes[0].jobIds, ['app-macos', 'app-ios', 'other-ios']);
      expect(outcomes[1].jobIds, ['other-ios']);
      expect(deployed, ['app macos', 'app ios', 'other ios']);
    });
  });

  test('a queued deploy is known by the job id the Workbench CLI '
      'prints', () async {
    const script = 'cli/Flutter/workbench/scripts/workbench';
    // Dart writes its build notice on the same line.
    workspace.write(
      script,
      '#!/bin/sh\nprintf "Running build hooks...17-a1\\tapp\\tios\\twaiting\\n"\n',
    );
    Process.runSync('chmod', ['755', workspace.at(script)]);
    expect(
      await MacTrainSteps(workspace.at('cli')).deploy('app', 'ios'),
      '17-a1',
    );
  });

  test('every package a change reaches is analyzed, and tested if it changed '
      'or its app is asked for', () {
    List<String> labels([List<String> asked = const []]) => [
      for (final check in AffectedChecks.of(workspace.root, [
        'Flutter/shared/shared.txt',
      ], asked: asked).checks)
        check.label,
    ];
    const analyses = [
      'flutter analyze in Flutter/app',
      'flutter analyze in Flutter/shared',
    ];
    expect(labels(), analyses);
    expect(labels(['app']), [...analyses, 'flutter test in Flutter/app']);
    workspace.write(
      'Flutter/app/test/app_test.dart',
      "testWidgets('opens', opens, tags: 'smoke');",
    );
    // An app that is not deployed runs no smoke test; a shared package does.
    expect(labels(), analyses);
    expect(labels(['app']), [...analyses, 'flutter test in Flutter/app']);
    workspace.repo('Flutter/middle', {
      'pubspec.yaml': 'dependencies:\n  shared:\n    path: ../shared\n',
      'test/middle_test.dart': "test('works', works, tags: 'smoke');",
    });
    expect(labels(), contains('smoke test in Flutter/middle'));
  });

  test('native code and new dependencies are built before landing, on their '
      'platform', () {
    List<String> builds(String file, [List<String> asked = const []]) => [
      for (final check in AffectedChecks.of(workspace.root, [
        file,
      ], asked: asked).checks)
        if (check.kind.isBuild) check.label,
    ];
    expect(builds('Flutter/app/macos/Runner/AppDelegate.swift'), [
      'flutter build macos in Flutter/app',
    ]);
    expect(builds('Flutter/shared/pubspec.yaml'), isEmpty);
    expect(builds('Flutter/shared/pubspec.yaml', ['app']), [
      'flutter build macos in Flutter/app',
      'flutter build ios in Flutter/app',
    ]);
    expect(builds('Flutter/app/a.txt'), isEmpty);
  });

  test("an app is not built for another app's native code or "
      'dependencies', () {
    workspace.repo('Flutter/other', {
      'pubspec.yaml': 'dependencies:\n  shared:\n    path: ../shared\n',
      'macos/keep': '',
    });
    List<String> builds(String ownChange) => [
      for (final check in AffectedChecks.of(
        workspace.root,
        ['Flutter/shared/shared.txt', ownChange],
        asked: ['app'],
      ).checks)
        if (check.kind.isBuild) check.label,
    ];
    expect(builds('Flutter/other/pubspec.yaml'), [
      'flutter build macos in Flutter/other',
    ]);
    expect(builds('Flutter/other/macos/keep'), [
      'flutter build macos in Flutter/other',
    ]);
  });

  test('documents and node scripts inside a package do not check or deploy the '
      'app', () {
    workspace.write('Flutter/app/scripts_service/service.mjs', '');
    workspace.write('Flutter/app/scripts_service/service.test.mjs', '');
    (List<TrainCheckKind>, int) reach(String file) {
      final affected = AffectedChecks.of(workspace.root, [file]);
      return (
        [for (final check in affected.checks) check.kind],
        affected.apps.length,
      );
    }

    expect(reach('Flutter/app/README.md').$1, isEmpty);
    expect(reach('Flutter/app/README.md').$2, 0);
    expect(reach('Flutter/app/scripts_service/service.mjs').$1, [
      TrainCheckKind.node,
    ]);
    expect(reach('Flutter/app/scripts_service/service.mjs').$2, 0);
    expect(reach('Flutter/app/lib/notes.md').$1, [
      TrainCheckKind.analyze,
      TrainCheckKind.test,
    ]);
    expect(reach('Flutter/app/lib/notes.md').$2, 1);
  });

  group('a suite the train ran in part', () {
    const owed = '$train/owed_full_suites.json';
    late List<List<String>?> suiteRuns;

    /// Ships a change to the one file that one of the app's tests imports.
    Future<void> landTested() async {
      workspace.write('Flutter/app/lib/a.dart', '');
      workspace.write(
        'Flutter/app/test/a_test.dart',
        "import '../lib/a.dart';",
      );
      workspace.write('Flutter/app/test/app_test.dart', '');
      workspace.commit('Flutter/app', 'tests');
      await commitInCopy(first, 'lib/a.dart', '// changed');
      final outcome = await runner(
        runCheck: (check, folder) async {
          if (check.kind == TrainCheckKind.test) suiteRuns.add(check.files);
          return null;
        },
      ).ship(first, apps: ['app']);
      expect(outcome.isLanded, isTrue);
    }

    Future<void> runOwed(FailedRun? Function(TrainCheck check) result) =>
        runner(
          runCheck: (check, folder) async {
            suiteRuns.add(check.files);
            return result(check);
          },
        ).runOwedFullSuites();

    setUp(() => suiteRuns = []);

    test('runs whole once after landing', () async {
      await landTested();
      expect(suiteRuns, [
        ['test/a_test.dart'],
      ]);
      suiteRuns.clear();
      await runOwed((_) => null);
      await runOwed((_) => null);
      expect(suiteRuns, [null]);
      expect(filed, isEmpty);
    });

    test('stays owed while it only runs out of time on an overloaded '
        'Mac', () async {
      await landTested();
      await runOwed((_) => timedOut(isOnOverloadedMac: true));
      expect(filed, isEmpty);
      expect(failedSuites, isEmpty);
      suiteRuns.clear();
      await runOwed((_) => null);
      expect(suiteRuns, [null]);
    });

    test('files what fails again on rerun, once', () async {
      await landTested();
      suiteRuns.clear();
      await runOwed((_) => failingAppTest);
      await runOwed((_) => failingAppTest);
      expect(suiteRuns, [
        null,
        ['test/app_test.dart'],
      ]);
      expect(filed, isEmpty);
      expect(
        failedSuites.single,
        allOf(
          startsWith('Full suite fails after landing: flutter test in '),
          contains('copy_0a1b2c3d'),
          contains('Bad state: boom'),
        ),
      );
    });

    test('files a test that passes on rerun as flaky', () async {
      await landTested();
      await runOwed((check) => check.files == null ? failingAppTest : null);
      expect(filed.single.heading, startsWith('Flaky test: '));
      expect(jsonDecode(workspace.read(owed)), isEmpty);
    });

    test('keeps a failure the service did not take, without running the suite '
        'again', () async {
      await landTested();
      suiteRuns.clear();
      final refusing = ReleaseTrainRunner(
        copies,
        runCheck: (check, folder, {progressFile, onFailedBeforeRerun}) async {
          suiteRuns.add(check.files);
          return failingAppTest;
        },
        resolveDependencies: (folder) async => true,
        formatDartFiles: (folder, files) async {},
        deploy: (appId, platform) async => null,
        fileFlakyTests: (tests) async {},
        fileFailedSuite: ({
          required heading,
          required app,
          required message,
        }) async => throw const FeedbackServiceFailure('unreachable'),
        holdReason: () async => null,
        urgentFeedbackIds: () async => const {},
        writeLine: said.add,
      );
      await expectLater(
        refusing.runOwedFullSuites(),
        throwsA(isA<FeedbackServiceFailure>()),
      );
      suiteRuns.clear();
      await runOwed((_) => null);
      expect(suiteRuns, isEmpty);
      expect(failedSuites.single, contains('Bad state: boom'));
      expect(jsonDecode(workspace.read(owed)), isEmpty);
    });
  });

  test('one package is checked at a time while memory is short', () async {
    await copies.make(first);
    workspace.write(inCopy(first, 'Flutter/shared/shared.txt'), 'two\n');
    workspace.commit(inCopy(first, 'Flutter/shared'), 'shared');
    int running = 0;
    int most = 0;
    final List<int?> notedAtOnce = [];
    final outcome = await runner(
      macLoad: () => const MacLoad(oneMinute: 2, cores: 8, memoryPressure: 2),
      runCheck: (check, folder) async {
        notedAtOnce.add(TrainQueue(copies.root).running()!.packagesAtOnce);
        running += 1;
        if (running > most) most = running;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        running -= 1;
        return null;
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(most, 1);
    // What the time estimate counts as the train's lanes.
    expect(notedAtOnce, everyElement(1));
  });

  test('two packages are checked at a time, and each step is timed', () async {
    await copies.make(first);
    workspace.write(inCopy(first, 'Flutter/shared/shared.txt'), 'two\n');
    workspace.commit(inCopy(first, 'Flutter/shared'), 'shared');
    int running = 0;
    int most = 0;
    // No check ends until two have run side by side, however slowly each
    // starts.
    final twoRunning = Completer<void>();
    final outcome = await runner(
      runCheck: (check, folder) async {
        running += 1;
        if (running > most) most = running;
        if (running == 2 && !twoRunning.isCompleted) twoRunning.complete();
        await twoRunning.future;
        running -= 1;
        return null;
      },
    ).ship(first);
    expect(outcome.isLanded, isTrue);
    expect(most, 2);
    final records = [
      for (final line
          in workspace.read('$train/timings.jsonl').trim().split('\n'))
        jsonDecode(line) as Map,
    ];
    // The train's own line follows its steps'.
    for (final step in records.take(records.length - 1)) {
      expect(step['loadAtStart'], lessThanOrEqualTo(step['load'] as num));
      expect(step['memoryPressure'], 1);
    }
    final steps = [for (final record in records) record['step']];
    expect(
      steps,
      containsAll([
        'stack',
        'flutter analyze in Flutter/app',
        'land and queue deploys',
        'train of 1',
      ]),
    );
    // What the Factory's timeline says the train carried.
    expect(
      (jsonDecode(
        workspace.read('$train/timings.jsonl').trim().split('\n').last,
      ) as Map)['items'],
      [first.substring(0, 8)],
    );
  });

  test('the queue and the running train name what will be checked, for the '
      'Factory to time', () async {
    await commitInCopy(first, 'a.txt', 'first\n');
    final noted = <List<dynamic>>[];
    await runner(
      beforeEachCheck: () async {
        for (final file in ['running.json', 'queue/copy_0a1b2c3d.json']) {
          noted.add(
            (jsonDecode(workspace.read('$train/$file')) as Map)['checks']
                as List<dynamic>,
          );
        }
      },
    ).ship(first);
    for (final checks in noted.take(2)) {
      expect(
        [for (final check in checks) '${check['kind']} ${check['folder']}'],
        ['analyze Flutter/app', 'test Flutter/app'],
      );
    }
  });
}
