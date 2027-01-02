import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/checks/test_run_processes.dart';
import 'package:workbench/checks/test_temp_files.dart';
import 'package:workbench/factory/factory_hold.dart';
import 'package:workbench/release_train/exclusive_file_lock.dart';
import 'package:workbench/tooling/this_process.dart';

/// The compiled program, as `scripts/timed_test` runs it, with a scratch folder
/// for the home it writes to.
void main() {
  final String workbench = Directory.current.path;
  final String program = path.join(
    workbench,
    '.workbench/feedback_factory/current/bundle/bin/feedback_factory',
  );
  late Directory root;
  late String copyPackage;

  setUpAll(() async {
    final ProcessResult build = await Process.run(
      path.join(workbench, 'feedback_service/mac/feedback-factory.sh'),
      ['--build'],
    );
    expect(build.exitCode, 0, reason: '${build.stderr}');
  });

  setUp(() async {
    final Directory created = await Directory.systemTemp.createTemp(
      'timed_test_',
    );
    root = Directory(created.resolveSymbolicLinksSync());
    final String copies = path.join(root.path, '.feedback_copies');
    copyPackage = path.join(copies, 'copy_ab', 'app');
    Directory(copyPackage).createSync(recursive: true);
    Link(path.join(copies, '0a1b2c3d-item')).createSync('copy_ab');
  });
  tearDown(() => root.delete(recursive: true));

  Future<({Process process, StringBuffer printed, Future<int> ended})> start(
    List<String> arguments, {
    String command = 'timed-test',
    Map<String, String> added = const {},
  }) async {
    final Map<String, String> environment = {...Platform.environment}
      ..removeWhere(
        (name, _) => const {
          'RELEASE_TRAIN_TEST_RUN',
          'NODE_TEST_CONTEXT',
          'TEST_FAILURES_FILE',
          'TEST_PROGRESS_FILE',
          'WORKBENCH_TEST_RUN',
        }.contains(name),
      );
    final Process process = await Process.start(
      program,
      [command, ...arguments],
      workingDirectory: copyPackage,
      includeParentEnvironment: false,
      environment: {
        ...environment,
        'HOME': root.path,
        'CLAUDE_CODE_SESSION_ID': 'session-one',
        'FEEDBACK_CODE_ROOT': root.path,
        'FEEDBACK_WORKBENCH': workbench,
        ...added,
      },
    );
    final printed = StringBuffer();
    final Future<void> read = Future.wait([
      process.stdout.transform(utf8.decoder).forEach(printed.write),
      process.stderr.transform(utf8.decoder).forEach(printed.write),
    ]);
    return (
      process: process,
      printed: printed,
      ended: read.then((_) => process.exitCode),
    );
  }

  List<Map<String, dynamic>> keptRuns() {
    final folder = Directory(path.join(root.path, '.claude', 'test-times'));
    if (!folder.existsSync()) return [];
    return [
      for (final entry in folder.listSync())
        if (entry is File && entry.path.endsWith('.json'))
          jsonDecode(entry.readAsStringSync()) as Map<String, dynamic>,
    ];
  }

  Future<void> until(bool Function() isSo) async {
    while (!isSo()) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  void write(String file, String source) =>
      File(path.join(copyPackage, file)).writeAsStringSync(source);

  test('a Node test run is kept with its session, item and file times, and '
      'read back per session', () async {
    write(
      'sums.test.mjs',
      "import { test } from 'node:test';\ntest('adds', () => {});\n"
          "test('breaks (badly)', () => { throw new Error('no'); });\n",
    );
    final run = await start(['sums.test.mjs']);
    expect(await run.ended, 1, reason: '${run.printed}');
    expect('${run.printed}', contains('Some tests failed.'));
    final Map<String, dynamic> kept = keptRuns().single;
    expect(
      [
        kept['project'],
        kept['session'],
        kept['feedbackIds'],
        kept['outcome'],
        kept['waitedMs'],
        (kept['files'] as List<dynamic>).map((file) => (file as Map)['file']),
      ],
      [
        'app',
        'session-one',
        ['0a1b2c3d-item'],
        'failed',
        0,
        ['sums.test.mjs'],
      ],
    );
    final read = await start([], command: 'test-times');
    await read.ended;
    expect(
      '${read.printed}',
      contains('session- (feedback 0a1b2c3d): 1 runs, waited 0.0 min'),
    );
  });

  test('a feedback copy runs its whole suite only when told to', () async {
    final run = await start([]);
    expect(await run.ended, 64, reason: '${run.printed}');
    expect('${run.printed}', contains('--whole-suite'));
    expect(keptRuns(), isEmpty);
  });

  test(
    'a run stopped while it waits for a slot keeps how long it waited',
    () async {
      final factory = Directory(path.join(root.path, '.workbench-factory'))
        ..createSync(recursive: true);
      final List<ExclusiveFileLock> taken = [
        for (var slot = 1; slot <= FactoryHold.testRunsAtOnce; slot++)
          ExclusiveFileLock.tryTake(
            path.join(factory.path, 'test-run-slot-$slot'),
          )!,
      ];
      final run = await start(['test/shelf_test.dart']);
      await until(() => '${run.printed}'.contains('Waiting:'));
      run.process.kill();
      expect(await run.ended, 143, reason: '${run.printed}');
      for (final lock in taken) {
        await lock.release();
      }
      final Map<String, dynamic> kept = keptRuns().single;
      expect(kept['outcome'], 'stopped');
      expect(kept['isWholeSuite'], isFalse);
      expect(kept['startedAt'], kept['endedAt']);
    },
  );

  // Nine files make eight bundles, so the first and the last share one, and the
  // last cannot start while the first hangs.
  test('a whole suite stopped for a hung test still runs what had not '
      'finished', () async {
    write(
      'pubspec.yaml',
      'name: app\n'
          'environment:\n  sdk: ^3.9.0\n'
          'dev_dependencies:\n  flutter_test:\n    sdk: flutter\n',
    );
    Directory(path.join(copyPackage, 'test')).createSync();
    String testFile(String body) =>
        "import 'dart:async';\n"
        "import 'dart:io';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        "void main() {\n  test('case', () async {\n$body\n  });\n}\n";
    // Hangs the first time only, so that it passes on its own.
    write(
      'test/a0_test.dart',
      testFile(
        "if (File('hung').existsSync()) return;\n"
        "File('hung').createSync();\n"
        'await Completer<void>().future;',
      ),
    );
    for (var index = 1; index < 8; index++) {
      write('test/a${index}_test.dart', testFile(''));
    }
    write(
      'test/a8_test.dart',
      testFile("fail('never reached in the bundle');"),
    );
    // The scratch home has no pub cache of its own.
    final Map<String, String> pubCache = {
      'PUB_CACHE': path.join(Platform.environment['HOME']!, '.pub-cache'),
    };
    final ProcessResult pubGet = await Process.run(
      '/opt/homebrew/bin/flutter',
      ['pub', 'get', '--offline'],
      workingDirectory: copyPackage,
      environment: pubCache,
    );
    expect(pubGet.exitCode, 0, reason: '${pubGet.stderr}');

    final run = await start(
      ['--whole-suite'],
      added: {...pubCache, 'STUCK_TEST_SECONDS': '3'},
    );
    expect(await run.ended, 1, reason: '${run.printed}');
    expect('${run.printed}', contains('STUCK: '));
    expect('${run.printed}', contains('never reached in the bundle'));
    // Two real Flutter runs, each compiling.
  }, timeout: const Timeout(Duration(seconds: 80)));

  test('on an overloaded Mac a run that passes in the end keeps what failed '
      'first, and records the memory pressure', () async {
    write(
      'pubspec.yaml',
      'name: app\n'
          'environment:\n  sdk: ^3.9.0\n'
          'dev_dependencies:\n  flutter_test:\n    sdk: flutter\n',
    );
    Directory(path.join(copyPackage, 'test')).createSync();
    String testFile(String body) =>
        "import 'dart:io';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        "void main() {\n  test('case', () {\n$body\n  });\n}\n";
    // Fails the first time only, so that it passes on its own.
    write(
      'test/a0_test.dart',
      testFile(
        "if (File('failed').existsSync()) return;\n"
        "File('failed').createSync();\n"
        "fail('only the first time');",
      ),
    );
    write('test/a1_test.dart', testFile(''));
    final Map<String, String> pubCache = {
      'PUB_CACHE': path.join(Platform.environment['HOME']!, '.pub-cache'),
    };
    final ProcessResult pubGet = await Process.run(
      '/opt/homebrew/bin/flutter',
      ['pub', 'get', '--offline'],
      workingDirectory: copyPackage,
      environment: pubCache,
    );
    expect(pubGet.exitCode, 0, reason: '${pubGet.stderr}');

    final String beforeRerun = path.join(root.path, 'before_rerun.json');
    final run = await start(
      ['--whole-suite'],
      added: {
        ...pubCache,
        'TEST_MAC_LOAD': '2,2',
        'TEST_FAILED_BEFORE_RERUN_FILE': beforeRerun,
      },
    );
    expect(await run.ended, 0, reason: '${run.printed}');
    final kept = jsonDecode(
      File(beforeRerun).readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(kept['bundledFiles'], isEmpty);
    expect('${kept['failures']}', contains('only the first time'));
    expect(keptRuns().single['memoryPressure'], 2);
    // Two real Flutter runs, each compiling.
  }, timeout: const Timeout(Duration(seconds: 80)));

  /// A test that says which processes are its, then never ends.
  String idling(String pidsFile) =>
      "import { test } from 'node:test';\n"
      "import { spawn } from 'node:child_process';\n"
      "import { writeFileSync } from 'node:fs';\n"
      "test('idles', async () => {\n"
      // The shell hides its environment, so it is found as a descendant.
      "  const shell = spawn('/bin/sh', ['-c', 'sleep 40; true']);\n"
      "  writeFileSync('$pidsFile', `\${process.pid} \${shell.pid}`);\n"
      '  await new Promise((done) => setTimeout(done, 40000));\n'
      '});\n';

  Future<List<int>> idlingProcesses(String pidsFile) async {
    final file = File(path.join(copyPackage, pidsFile));
    await until(
      () => file.existsSync() && file.readAsStringSync().contains(' '),
    );
    return [for (final id in file.readAsStringSync().split(' ')) int.parse(id)];
  }

  test('stopping a run ends what it started', () async {
    write('idle.test.mjs', idling('pids'));
    final run = await start(['idle.test.mjs']);
    final List<int> started = await idlingProcesses('pids');
    run.process.kill();
    await run.ended;
    await until(() => !started.any(isProcessAlive));
  });

  Directory scratchTemp() =>
      Directory(path.join(root.path, 'temp'))..createSync();

  List<String> runFoldersIn(Directory temp) => [
    for (final entry in temp.listSync())
      if (entry is Directory) path.basename(entry.path),
  ];

  // Writes to the temp directory it is given, says where, and idles.
  String writingTempFile(String folderFile) =>
      "import { test } from 'node:test';\n"
      "import { tmpdir } from 'node:os';\n"
      "import { writeFileSync, renameSync } from 'node:fs';\n"
      "test('writes', async () => {\n"
      "  writeFileSync(tmpdir() + '/left.bin', Buffer.alloc(3 << 20));\n"
      "  writeFileSync('$folderFile.new', tmpdir());\n"
      "  renameSync('$folderFile.new', '$folderFile');\n"
      "  await new Promise((done) => setTimeout(done, 40000));\n"
      "});\n";

  Future<String> folderToldIn(String folderFile) async {
    final told = File(path.join(copyPackage, folderFile));
    await until(told.existsSync);
    return told.readAsStringSync();
  }

  List<Map<String, dynamic>> deadRuns() {
    final folder = Directory(
      path.join(root.path, '.claude', 'test-times', 'dead-runs'),
    );
    return [
      if (folder.existsSync())
        for (final entry in folder.listSync().whereType<File>())
          jsonDecode(entry.readAsStringSync()) as Map<String, dynamic>,
    ];
  }

  test('a run has a temp folder of its own, gone once it ends', () async {
    final Directory temp = scratchTemp();
    final added = {'TMPDIR': temp.path};
    write('writes.test.mjs', writingTempFile('folder'));
    write(
      'quick.test.mjs',
      "import { test } from 'node:test';\n"
          "import { tmpdir } from 'node:os';\n"
          "import { chmodSync, mkdirSync, writeFileSync } from 'node:fs';\n"
          "test('ok', () => {\n"
          "  mkdirSync(tmpdir() + '/locked');\n"
          "  writeFileSync(tmpdir() + '/locked/file', 'x');\n"
          "  chmodSync(tmpdir() + '/locked', 0o500);\n"
          "});\n",
    );
    final stopped = await start(['writes.test.mjs'], added: added);
    final String folder = await folderToldIn('folder');
    expect(path.isWithin(temp.path, folder), isTrue);

    // Another run that begins and ends meanwhile leaves it alone.
    final quick = await start(['quick.test.mjs'], added: added);
    expect(await quick.ended, 0, reason: '${quick.printed}');
    expect(runFoldersIn(temp), [path.basename(folder)]);
    expect(File(path.join(folder, 'left.bin')).existsSync(), isTrue);

    Future<TestTempFiles> reported() async {
      final TestTempFiles files = await const TestRunProcesses().readTempFiles(
        testTimesFolder: path.join(root.path, '.claude', 'test-times'),
      );
      return TestTempFiles.fromJson(
        jsonDecode(jsonEncode(files.toJson())) as Map<String, dynamic>,
      );
    }

    final TestTempFiles whileGoing = await reported();
    expect(whileGoing.ongoing.single.bytes, greaterThanOrEqualTo(3 << 20));
    expect(whileGoing.notYetRemovedBytes, 0);
    expect(File(path.join(folder, 'left.bin')).existsSync(), isTrue);

    stopped.process.kill();
    expect(await stopped.ended, 143);
    expect((await reported()).totalBytes, 0);
    expect(runFoldersIn(temp), isEmpty);
    expect(deadRuns(), isEmpty);
  });

  test(
    'what a killed run left is removed by the next, and kept on record',
    () async {
      final Directory temp = scratchTemp();
      final added = {'TMPDIR': temp.path};
      write('writes.test.mjs', writingTempFile('folder'));
      write(
        'quick.test.mjs',
        "import { test } from 'node:test';\ntest('ok', () => {});\n",
      );
      final killed = await start(['writes.test.mjs'], added: added);
      await folderToldIn('folder');
      killed.process.kill(ProcessSignal.sigkill);
      await killed.process.exitCode;
      expect(runFoldersIn(temp), hasLength(1));

      final next = await start(['quick.test.mjs'], added: added);
      expect(await next.ended, 0, reason: '${next.printed}');
      expect('${next.printed}', contains('Removed 3 MB of temp files'));
      expect(runFoldersIn(temp), isEmpty);
      expect(deadRuns().single, containsPair('death', 'runnerGone'));
      expect(deadRuns().single['bytes'], greaterThanOrEqualTo(3 << 20));
    },
  );

  test('a run whose output nobody reads any more ends, leaves nothing and is '
      'kept on record', () async {
    final Directory temp = scratchTemp();
    write(
      'pubspec.yaml',
      'name: app\n'
          'environment:\n  sdk: ^3.9.0\n'
          'dev_dependencies:\n  flutter_test:\n    sdk: flutter\n',
    );
    Directory(path.join(copyPackage, 'test')).createSync();
    write(
      'test/talks_test.dart',
      "import 'package:flutter_test/flutter_test.dart';\n"
          "void main() {\n  test('talks', () async {\n"
          "    for (var line = 0; line < 400; line++) {\n"
          "      print('line \$line');\n"
          '      await Future<void>.delayed(const Duration(milliseconds: 100));\n'
          '    }\n  });\n}\n',
    );
    final Map<String, String> environment = {
      ...Platform.environment,
      'HOME': root.path,
      'PUB_CACHE': path.join(Platform.environment['HOME']!, '.pub-cache'),
      'TMPDIR': temp.path,
      'FEEDBACK_CODE_ROOT': root.path,
      'FEEDBACK_WORKBENCH': workbench,
    }..remove('WORKBENCH_TEST_RUN');
    final ProcessResult pubGet = await Process.run(
      '/opt/homebrew/bin/flutter',
      ['pub', 'get', '--offline'],
      workingDirectory: copyPackage,
      environment: environment,
    );
    expect(pubGet.exitCode, 0, reason: '${pubGet.stderr}');

    final ProcessResult piped = await Process.run(
      '/bin/bash',
      [
        '-c',
        r'"$@" 2>/dev/null | head -2; exit ${PIPESTATUS[0]}',
        'bash',
        program,
        'timed-test',
        'test/talks_test.dart',
      ],
      workingDirectory: copyPackage,
      includeParentEnvironment: false,
      environment: environment,
    );
    expect(piped.exitCode, 141, reason: '${piped.stdout}');
    expect(temp.listSync(), isEmpty);
    expect(deadRuns().single, containsPair('death', 'outputCut'));
    expect(keptRuns().single['outcome'], 'stopped');
  }, timeout: const Timeout(Duration(seconds: 80)));

  test('the next run ends what a killed one left, and leaves alone what only '
      'mentions the variable', () async {
    write('idle.test.mjs', idling('pids'));
    write(
      'quick.test.mjs',
      "import { test } from 'node:test';\ntest('ok', () => {});\n",
    );
    final run = await start(['idle.test.mjs']);
    final List<int> started = await idlingProcesses('pids');
    final Process bystander = await Process.start('/bin/sh', [
      '-c',
      'sleep 40; true',
      'WORKBENCH_TEST_RUN=${root.path}/.claude/test-times/running/${run.process.pid}',
    ]);
    addTearDown(() => bystander.kill(ProcessSignal.sigkill));
    run.process.kill(ProcessSignal.sigkill);
    await run.process.exitCode;
    // Any test run on this Mac may end them first.
    await (await start(['quick.test.mjs'])).ended;
    await until(() => !started.any(isProcessAlive));
    expect(isProcessAlive(bystander.pid), isTrue);
  });
}
