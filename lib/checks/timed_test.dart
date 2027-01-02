import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;

import '../factory/factory_hold.dart';
import '../factory/test_run_slot.dart';
import '../release_train/check_failure.dart';
import '../release_train/mac_load.dart';
import '../tooling/this_process.dart';
import 'flutter_test_report.dart';
import 'stuck_test_watch.dart';
import 'test_bundles.dart';
import 'test_run_processes.dart';
import 'test_temp_files.dart';
import 'test_temp_folders.dart';
import 'timed_test_run_record.dart';

/// Options that leave tests out of the files they name.
final _narrowing = RegExp(
  r'^(?:-n|-N|-t|-x|--name|--plain-name|--tags|--exclude-tags)(?:=|$)',
);

/// What one `flutter test` or `node --test` came to.
class const _Outcome({
  required final int exitCode,
  required final List<TimedTestFile> files,
  final FlutterTestReport? report,
  final int? stuckTestId,
  final bool isOutputHeld = false,

  /// What it printed, shown as it ran unless it was held.
  final List<int> output = const [],

  /// Whether the Mac was overloaded as the run began or ended.
  final bool isOnOverloadedMac = false,
});

/// `flutter test`, timed per test file, so that Workbench can rank the slow
/// ones. `scripts/timed_test` runs it, from a package folder, with the
/// arguments `flutter test` takes. It prints only failures, the slowest files
/// and the verdict, so that a session reads no more than it needs.
///
/// Given JavaScript files, or `--node` first among the arguments where none is
/// named, it runs `node --test` with them instead, timed the same way. Those
/// take no test slot.
///
/// Each run is kept as a [TimedTestRun]. In a feedback session's copy the whole
/// suite runs only with `--whole-suite`: the release train runs it anyway, and
/// it holds a test slot for minutes. While it runs,
/// `~/.claude/test-times/running/<pid>` exists. With `--untimed` first, no file
/// is written for it. With TEST_PROGRESS_FILE, how far along each file is gets
/// appended there as the run goes, as `node_progress_reporter.mjs` does. With no
/// other arguments the whole suite runs as bundles ([TestBundler]).
///
/// What a run failed with is kept before another run's verdict replaces its
/// own, in the file TEST_FAILED_BEFORE_RERUN_FILE names as a
/// [FailedBeforeRerun], which also says what to report as flaky.
///
/// On an overloaded Mac ([MacLoad]) a file that passes alone is not taken as
/// leaking state, unless its error says so, and files that still fail run once
/// more, one at a time. Short of memory, fewer files and runs go side by side.
///
/// The failing tests, with their errors and stacks, are kept for 7 days in
/// `~/.claude/test-times/failed/`, or in the file TEST_FAILURES_FILE names. A
/// test left unfinished for STUCK_TEST_SECONDS (90) ends the run, named.
/// Each run has a temp folder of its own (`TestTempFolders`), removed with
/// everything else it started when it ends. Stopping this, the process that
/// called it, or reading what it prints, ends the run. Each run first ends and
/// removes what an earlier one, killed outright, left behind.
class TimedTest(
  final String workbenchRoot, {
  required final Map<String, String> environment,
  required final FactoryHold factoryHold,
}) {
  static const _keptFor = Duration(days: 7);
  static const _listedSlowest = 3;
  static const _processes = TestRunProcesses();

  final String _packageFolder = Directory.current.path;

  String get _home => environment['HOME']!;

  String get _folder => path.join(_home, '.claude', 'test-times');

  bool get _isForTrain => environment['RELEASE_TRAIN_TEST_RUN'] == '1';

  String get _project => path.basename(_packageFolder);

  /// Of the items worked on in the feedback copy this runs in, if it is one.
  List<String> get _feedbackIds {
    final String? copy = TestRunSlots.copyOf(_packageFolder);
    if (copy == null) return const [];
    return TestRunSlots.feedbackIdsIn(
      _packageFolder.substring(0, _packageFolder.indexOf('/$copy')),
      copy,
    );
  }

  TestRunOwner get _owner => TestRunOwner(
    project: _project,
    feedbackIds: _feedbackIds,
    isForTrain: _isForTrain,
  );

  MacLoad get _macLoad => MacLoad.nowOrSetBy(environment);

  late final File _report = File(
    path.join(Directory.systemTemp.path, 'test-report-$pid.jsonl'),
  );

  late final TestBundler _bundler = TestBundler(
    File(
      environment['TEST_UNBUNDLED_LIST'] ??
          path.join(_home, '.claude', 'test-unbundled.json'),
    ),
  );

  late final Duration _stuckAfter = Duration(
    seconds: int.parse(environment['STUCK_TEST_SECONDS'] ?? '90'),
  );

  List<String> _testArguments = [];
  bool _isTimed = true;
  bool _isWholeSuite = false;
  DateTime? _waitStartedAt;
  DateTime? _startedAt;
  double _loadAtStart = 0;
  int _memoryPressureAtStart = 1;
  final List<CheckFailure> _failuresBeforeRerun = [];
  final List<int> _outputBeforeRerun = [];
  List<String> _flakyBundledFiles = const [];
  List<String> _flakyOtherFiles = const [];
  bool _isCrashPassedOnRerun = false;
  late final File _failuresBeforeRerunFile = File(
    path.join(
      _folder,
      'failed',
      '${DateTime.now().millisecondsSinceEpoch}-$pid-before-rerun.json',
    ),
  );
  HeldTestRun? _testRun;
  Future<int>? _stopping;

  /// A run stopped while it says how it came out keeps that, not the stop.
  bool _isRecordKept = false;

  Future<double> _load() async {
    final ProcessResult load = await Process.run('/usr/sbin/sysctl', [
      '-n',
      'vm.loadavg',
    ]);
    return double.parse((load.stdout as String).split(' ')[1]);
  }

  /// Runs it and returns the exit code. A stop by signal, or the caller dying,
  /// exits the process itself.
  Future<int> run(List<String> arguments) async {
    _isTimed = arguments.firstOrNull != '--untimed';
    final List<String> given = _isTimed ? arguments : arguments.sublist(1);
    _testArguments = [
      for (final argument in given)
        if (argument != '--whole-suite' && argument != '--node') argument,
    ];
    final bool isNodeRun =
        given.contains('--node') ||
        _testArguments.any(RegExp(r'\.[mc]?[jt]s$').hasMatch);
    final bool namesFiles = _testArguments.any(
      (argument) =>
          RegExp(r'\.(?:dart|[mc]?[jt]s)$').hasMatch(argument) ||
          argument.startsWith('test'),
    );
    _isWholeSuite = !namesFiles && !_testArguments.any(_narrowing.hasMatch);
    if (_isWholeSuite &&
        TestRunSlots.copyOf(_packageFolder) != null &&
        !_isForTrain &&
        !given.contains('--whole-suite')) {
      stderr.writeln(
        'Not run: in a feedback copy, name the test files your change touches, '
        'as the release train runs the whole suite. If you do need all of it '
        'here, add --whole-suite.',
      );
      return 64;
    }
    _loadAtStart = await _load();
    _memoryPressureAtStart = _macLoad.memoryPressure;
    _endWhenStopped();
    (await _processes.endAbandoned(testTimesFolder: _folder)).log
        .forEach(stdout.writeln);
    final String? holdReason = await factoryHold.reason();
    if (holdReason != null) {
      stderr.writeln(holdReason);
      return 75;
    }
    if (!isNodeRun) _waitStartedAt = DateTime.now();
    final TestRunSlot? slot = isNodeRun
        ? null
        : await TestRunSlots(
            factoryHold.folder,
            atOnceNow: () => _macLoad.testRunsAtOnce,
          ).take(
            isForTrain: _isForTrain,
            runFolder: _packageFolder,
            sessionId: environment['CLAUDE_CODE_SESSION_ID'],
            log: stdout.writeln,
          );
    Directory(path.join(_folder, 'running')).createSync(recursive: true);
    _startedAt = DateTime.now();
    _loadAtStart = await _load();
    _memoryPressureAtStart = _macLoad.memoryPressure;
    final _Outcome outcome = isNodeRun
        ? await _runNodeTest()
        : await _runFlutterSuite();
    final DateTime endedAt = DateTime.now();

    if (outcome.exitCode != 0 && !isNodeRun) {
      final List<CheckFailure> failures = _failuresOf(outcome);
      _keepFailures(failures);
      final String? rerun = _rerunCommand(failures);
      if (rerun != null) stdout.writeln('Rerun only what failed:\n  $rerun');
    }
    await _keepRunRecord(
      outcome.exitCode == 0 ? 'passed' : 'failed',
      outcome.files,
    );
    if (_isTimed) {
      final List<TimedTestFile> slowest = [...outcome.files]
        ..sort((a, b) => b.length.compareTo(a.length));
      for (final file in slowest.take(_listedSlowest)) {
        stdout.writeln(
          '${(file.length.inMilliseconds / 1000).toStringAsFixed(1)}s '
          '${file.file}',
        );
      }
    }
    final int waitedSeconds = _waitStartedAt == null
        ? 0
        : (_startedAt!.difference(_waitStartedAt!).inMilliseconds / 1000)
              .round();
    stdout.writeln(
      '${outcome.files.length} test files in '
      '${(endedAt.difference(_startedAt!).inMilliseconds / 1000).round()}s'
      '${waitedSeconds > 0 ? ', after waiting ${waitedSeconds}s for a test slot' : ''}',
    );
    stdout.writeln(
      outcome.exitCode == 0 ? 'All tests passed!' : 'Some tests failed.',
    );
    await slot?.release();
    return outcome.exitCode;
  }

  void _endWhenStopped() {
    for (final (signal, exitCode) in [
      (ProcessSignal.sighup, 129),
      (ProcessSignal.sigint, 130),
      (ProcessSignal.sigterm, 143),
    ]) {
      signal.watch().listen((_) => _stop(exitCode));
    }
    // A caller that dies sends no signal; this process just gets another parent.
    final int callerId = parentProcessId();
    Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (parentProcessId() != callerId) _stop(1);
    });
    for (final output in [stdout, stderr]) {
      unawaited(_stopOnceUnread(output));
    }
  }

  /// Ends the run once nobody reads [output] any more, as when it is piped into
  /// `head`. Exits as a program does that SIGPIPE ends.
  Future<void> _stopOnceUnread(Stdout output) async {
    try {
      await output.done;
    } on IOException {
      await _stop(141, death: TestRunDeath.outputCut);
    }
  }

  Future<void> _stop(int exitCode, {TestRunDeath? death}) async {
    if (_stopping != null) return;
    _stopping = Future.value(exitCode);
    await _keepRunRecord('stopped', const []);
    final report = _flutterReport();
    _keepFailures(
      report.failures(
        unfinishedIds: report.unfinishedTests.keys,
        unfinishedError: 'Still running when the run was stopped.',
      ),
    );
    await _testRun?.end(death: death);
    if (_report.existsSync()) _report.deleteSync();
    exit(exitCode);
  }

  String _readReport() {
    try {
      return utf8.decode(_report.readAsBytesSync(), allowMalformed: true);
    } on PathNotFoundException {
      return '';
    }
  }

  FlutterTestReport _flutterReport([
    Map<String, List<String>> bundles = const {},
  ]) => FlutterTestReport(
    _readReport(),
    packageFolder: _packageFolder,
    bundles: bundles,
  );

  void _forgetOldRuns(String folder) {
    final DateTime keptSince = DateTime.now().subtract(_keptFor);
    for (final entry in Directory(folder).listSync()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        if (entry.lastModifiedSync().isBefore(keptSince)) entry.deleteSync();
      } on PathNotFoundException {
        // Another run forgot it first.
      }
    }
  }

  List<CheckFailure> _failuresOf(_Outcome run) => run.report!.failures(
    unfinishedIds: [?run.stuckTestId],
    unfinishedError:
        'Had not finished after ${_stuckAfter.inSeconds}s, so the run was '
        'stopped.',
  );

  /// Writes [failures] to [file], by default the one TEST_FAILURES_FILE names,
  /// or a new one in the folder of kept failures.
  void _keepFailures(List<CheckFailure> failures, {File? file}) {
    if (failures.isEmpty) return;
    final String? namedFile = environment['TEST_FAILURES_FILE'];
    final String failedFolder = path.join(_folder, 'failed');
    final File keptIn =
        file ??
        File(
          namedFile ??
              path.join(
                failedFolder,
                '${DateTime.now().millisecondsSinceEpoch}-$pid.json',
              ),
        );
    keptIn.parent.createSync(recursive: true);
    keptIn.writeAsStringSync(
      jsonEncode([for (final failure in failures) failure.toJson()]),
    );
    stdout.writeln('Failing tests kept in ${keptIn.path}');
    if (keptIn.parent.path == failedFolder) _forgetOldRuns(failedFolder);
  }

  /// Keeps what [run] failed with, before another run's verdict replaces its
  /// own: that run may pass, and nothing else would then say what failed.
  void _keepBeforeRerun(_Outcome run) {
    final List<CheckFailure> failures = _failuresOf(run);
    _failuresBeforeRerun.addAll(failures);
    _outputBeforeRerun.addAll(run.output);
    if (environment['TEST_FAILED_BEFORE_RERUN_FILE'] != null) {
      _writeForTrain();
      return;
    }
    // A crash names no test, so what it printed is all there is to say.
    if (failures.isEmpty && run.isOutputHeld) stdout.add(run.output);
    _keepFailures(_failuresBeforeRerun, file: _failuresBeforeRerunFile);
  }

  /// For the release train, which keeps the failed runs and files what is
  /// flaky.
  void _writeForTrain() {
    final String? namedFile = environment['TEST_FAILED_BEFORE_RERUN_FILE'];
    if (namedFile == null) return;
    File(namedFile).writeAsStringSync(
      jsonEncode(
        FailedBeforeRerun(
          bundledFiles: _flakyBundledFiles,
          otherFiles: _flakyOtherFiles,
          isCrashPassedOnRerun: _isCrashPassedOnRerun,
          failures: _failuresBeforeRerun,
          output: utf8.decode(_outputBeforeRerun, allowMalformed: true),
        ).toJson(),
      ),
    );
  }

  Future<void> _keepRunRecord(String outcome, List<TimedTestFile> files) async {
    if (!_isTimed || _isRecordKept) return;
    _isRecordKept = true;
    final endedAt = DateTime.now();
    final DateTime startedAt = _startedAt ?? endedAt;
    final run = TimedTestRun(
      project: _project,
      startedAt: startedAt,
      endedAt: endedAt,
      // The busier of the two, as the one-minute load lags behind what starts.
      load: max(_loadAtStart, await _load()),
      memoryPressure: max(_memoryPressureAtStart, _macLoad.memoryPressure),
      waited: _waitStartedAt == null
          ? Duration.zero
          : startedAt.difference(_waitStartedAt!),
      outcome: outcome,
      session: environment['CLAUDE_CODE_SESSION_ID'],
      feedbackIds: _feedbackIds,
      isForTrain: _isForTrain,
      // A run that timed no file says nothing of how long the suite takes.
      isWholeSuite: _isWholeSuite && files.isNotEmpty,
      files: files,
    );
    Directory(_folder).createSync(recursive: true);
    File(path.join(_folder, '${endedAt.millisecondsSinceEpoch}-$pid.json'))
        .writeAsStringSync(jsonEncode(run.toJson()));
    _forgetOldRuns(_folder);
  }

  /// What the run starts gets this process's environment, without what is only
  /// for this run: not for the runs that the tests themselves start.
  Map<String, String> _childEnvironment(HeldTestRun testRun) =>
      {...environment, ...testRun.environment}
        ..removeWhere((name, _) => _ownVariables.contains(name));

  /// The last two are what the script that compiles this sets.
  static const _ownVariables = {
    'TEST_FAILURES_FILE',
    'TEST_PROGRESS_FILE',
    'TEST_FAILED_BEFORE_RERUN_FILE',
    'FEEDBACK_CODE_ROOT',
    'FEEDBACK_WORKBENCH',
    'TEST_MAC_LOAD',
  };

  /// One `flutter test` of [targets]. With [isOutputHeld] what it prints only
  /// comes back instead of also showing, as a run that may be repeated has no
  /// verdict yet.
  Future<_Outcome> _runFlutterTest(
    List<String> targets, {
    Map<String, List<String>> bundles = const {},
    bool isOutputHeld = false,
    int? filesAtOnce,

    /// How the progress file names a file's state.
    String Function({required String file, required String state})? shownAs,
  }) async {
    final HeldTestRun testRun = _testRun = await _processes.hold(
      path.join(_folder, 'running', '$pid'),
      owner: _owner,
    );
    final runStartedAt = DateTime.now();
    final String? progressFile = environment['TEST_PROGRESS_FILE'];
    final writtenStates = <String, String>{};
    void noteProgress() {
      if (progressFile == null) return;
      final changed = StringBuffer();
      for (final MapEntry(key: file, value: progress) in _flutterReport(
        bundles,
      ).progress.entries) {
        final String state =
            shownAs?.call(file: file, state: progress.state) ?? progress.state;
        if (writtenStates[file] == state) continue;
        writtenStates[file] = state;
        changed.writeln(
          jsonEncode({
            'file': file,
            'state': state,
            'startedAt':
                runStartedAt.millisecondsSinceEpoch + progress.startedMs,
            'ms': ?progress.ms,
          }),
        );
      }
      if (changed.isNotEmpty) {
        File(progressFile).writeAsStringSync('$changed', mode: FileMode.append);
      }
    }

    final Timer? progressWatch = progressFile == null
        ? null
        : Timer.periodic(const Duration(seconds: 1), (_) => noteProgress());
    await stdout.flush();
    final MacLoad loadBefore = _macLoad;
    final int? concurrency = filesAtOnce ?? loadBefore.testFilesAtOnce;
    final Process flutterTest = await Process.start(
      '/opt/homebrew/bin/flutter',
      [
        'test',
        '--reporter=failures-only',
        '--file-reporter=json:${_report.path}',
        if (concurrency != null) '--concurrency=$concurrency',
        ...targets,
      ],
      environment: _childEnvironment(testRun),
      includeParentEnvironment: false,
    );
    final output = <int>[];
    final Future<List<void>> read = Future.wait([
      for (final (printed, shownOn) in [
        (flutterTest.stdout, stdout),
        (flutterTest.stderr, stderr),
      ])
        printed.forEach((bytes) {
          output.addAll(bytes);
          if (!isOutputHeld) shownOn.add(bytes);
        }),
    ]);
    // Flutter may exit cleanly when asked to stop, which says nothing of the
    // tests.
    int? stuckTestId;
    final stuckWatch = StuckTestWatch(
      report: _report,
      stuckAfter: _stuckAfter,
      log: stderr.writeln,
      endTestRun: (testId) {
        stuckTestId = testId;
        return testRun.end();
      },
    )..start();
    final int exitCode = await flutterTest.exitCode;
    stuckWatch.stop();
    final bool isOnOverloadedMac =
        loadBefore.isOverloaded || _macLoad.isOverloaded;
    await testRun.end();
    await read;
    progressWatch?.cancel();
    noteProgress();
    // A stop under way still reads the report.
    if (_stopping != null) await Completer<void>().future;
    final FlutterTestReport report = _flutterReport(bundles);
    if (_report.existsSync()) _report.deleteSync();
    return _Outcome(
      exitCode: stuckTestId == null ? exitCode : 1,
      files: report.files,
      report: report,
      stuckTestId: stuckTestId,
      output: output,
      isOutputHeld: isOutputHeld,
      isOnOverloadedMac: isOnOverloadedMac,
    );
  }

  /// The run asked for: the whole suite as bundles, whose failures are then run
  /// on their own, along with any file a failed run ended without finishing.
  Future<_Outcome> _runFlutterSuite() async {
    final TestBundles? bundled = _testArguments.isEmpty
        ? _bundler.write(_packageFolder, project: _project)
        : null;
    if (bundled == null) {
      return _rerunOneAtATime(await _runFlutterTest(_testArguments));
    }
    final _Outcome outcome = await _runFlutterTest(
      bundled.targets,
      bundles: bundled.bundles,
      isOutputHeld: true,
      // Whatever fails here is rerun alone below.
      shownAs: ({required file, required state}) =>
          state == 'failed' ? 'rerunning' : state,
    );
    bundled.remove();
    final List<String> bundledFiles = [
      for (final files in bundled.bundles.values) ...files,
    ];
    final Set<String> failedFiles = outcome.report!.failedFiles;
    // A stuck test stops the whole run, and a crash ends the rest of its
    // bundle: neither says anything of the files they kept from finishing.
    final Set<String> unfinishedFiles = outcome.exitCode == 0
        ? const {}
        : bundled.testFiles.toSet().difference(outcome.report!.finishedFiles);
    // A failure that names no file, such as a crash, could be any bundled
    // one's.
    final List<String> suspects = outcome.exitCode != 0 && failedFiles.isEmpty
        ? bundledFiles
        : bundledFiles.where(failedFiles.contains).toList();
    if (suspects.isEmpty && unfinishedFiles.isEmpty) {
      stdout.add(outcome.output);
      return _rerunOneAtATime(outcome);
    }
    final List<String> failedAlone = [
      for (final file in failedFiles)
        if (!bundledFiles.contains(file)) file,
    ];
    final Set<String> rerunFiles = {
      ...suspects,
      ...failedAlone,
      ...unfinishedFiles,
    };
    stdout.writeln(
      'Running ${rerunFiles.length} test files on their own, as the bundled run '
      'failed.',
    );
    _keepBeforeRerun(outcome);
    final _Outcome rerun = await _runFlutterTest(
      [...rerunFiles],
      shownAs: ({required file, required state}) => switch (state) {
        'running' when failedFiles.contains(file) => 'rerunning',
        'passed' when failedFiles.contains(file) => 'flaky',
        _ => state,
      },
    );
    final Set<String> failedAgain = rerun.report!.failedFiles;
    // A rerun that crashed, in no known file, clears none of them.
    if (rerun.exitCode != 0 && failedAgain.isEmpty) {
      return _wholeSuiteOutcome(outcome, rerun);
    }
    // A rerun that failed may have been stopped before it reached a file.
    final Set<String> finishedAgain = rerun.report!.finishedFiles;
    List<String> passing(List<String> files) => [
      for (final file in files)
        if (!failedAgain.contains(file) &&
            (rerun.exitCode == 0 || finishedAgain.contains(file)))
          file,
    ];
    // After a crash no file is known to be at fault, so none is singled out.
    final List<String> passedOnItsOwn = failedFiles.isEmpty
        ? const []
        : passing(suspects);
    // What an overloaded Mac failed says nothing of a file, unless its error
    // does. A leak shows again in a run under normal conditions.
    final Set<String?> leaking = {
      for (final failure in outcome.report!.failures())
        if (failure.showsLeakedState) failure.file,
    };
    List<String> believed(List<String> files) => [
      for (final file in files)
        if (!outcome.isOnOverloadedMac || leaking.contains(file)) file,
    ];
    final List<String> failedByBundling = believed(passedOnItsOwn);
    if (failedByBundling.length < passedOnItsOwn.length) {
      stdout.writeln(
        'Not taken as leaked state, as the Mac was overloaded: '
        '${passedOnItsOwn.length - failedByBundling.length} files that passed '
        'alone.',
      );
    }
    if (failedByBundling.isNotEmpty) {
      _bundler.keepUnbundled(_project, failedByBundling);
      stdout.writeln(
        'Kept out of bundles from now on, as they pass alone:\n  '
        '${failedByBundling.join('\n  ')}',
      );
    }
    _flakyBundledFiles = failedByBundling;
    _flakyOtherFiles = believed(passing(failedAlone));
    _isCrashPassedOnRerun =
        !outcome.isOnOverloadedMac &&
        failedFiles.isEmpty &&
        rerun.exitCode == 0;
    _writeForTrain();
    return _rerunOneAtATime(_wholeSuiteOutcome(outcome, rerun));
  }

  /// [failed] as it is, unless the Mac was overloaded: then the files that
  /// failed run again one at a time, and that says how the run came out. Not
  /// when the run ended under a test, as a stuck one, or a failure names no
  /// file, as files may not have run, nor when options narrow which tests run.
  Future<_Outcome> _rerunOneAtATime(_Outcome failed) async {
    if (failed.exitCode == 0 ||
        !failed.isOnOverloadedMac ||
        failed.report!.unfinishedTests.isNotEmpty ||
        _testArguments.any((argument) => argument.startsWith('-'))) {
      return failed;
    }
    final List<CheckFailure> failures = failed.report!.failures();
    if (failures.isEmpty ||
        !failures.every((failure) => failure.namesTestFile)) {
      return failed;
    }
    final Set<String> files = failed.report!.failedFiles;
    stdout.writeln(
      'The Mac is overloaded, so ${files.length} failed test files run again '
      'one at a time.',
    );
    _keepBeforeRerun(failed);
    return _wholeSuiteOutcome(
      failed,
      await _runFlutterTest([...files], filesAtOnce: 1),
    );
  }

  _Outcome _wholeSuiteOutcome(_Outcome first, _Outcome rerun) {
    final Map<String, TimedTestFile> files = {
      for (final file in [...first.files, ...rerun.files]) file.file: file,
    };
    return _Outcome(
      exitCode: rerun.exitCode,
      files: files.values.toList(),
      report: rerun.report,
      output: rerun.output,
      isOutputHeld: rerun.isOutputHeld,
      stuckTestId: rerun.stuckTestId,
      isOnOverloadedMac: first.isOnOverloadedMac || rerun.isOnOverloadedMac,
    );
  }

  /// `node --test` of the files named, timed per file by
  /// `node_file_times_reporter.mjs`. The tests of one file run one after
  /// another, so their times add up.
  Future<_Outcome> _runNodeTest() async {
    final HeldTestRun testRun = _testRun = await _processes.hold(
      path.join(_folder, 'running', '$pid'),
      owner: _owner,
    );
    await stdout.flush();
    final Process nodeTest = await Process.start(
      '/opt/homebrew/bin/node',
      [
        '--test',
        '--test-timeout=60000',
        '--test-reporter=dot',
        '--test-reporter-destination=stdout',
        '--test-reporter=${path.join(workbenchRoot, 'agent_work', 'node_file_times_reporter.mjs')}',
        '--test-reporter-destination=${_report.path}',
        ..._testArguments,
      ],
      environment: _childEnvironment(testRun),
      includeParentEnvironment: false,
      mode: ProcessStartMode.inheritStdio,
    );
    final int exitCode = await nodeTest.exitCode;
    await testRun.end();
    if (_stopping != null) await Completer<void>().future;
    final byFile = <String, List<Map<String, dynamic>>>{};
    for (final line in const LineSplitter().convert(_readReport())) {
      final test = jsonDecode(line) as Map<String, dynamic>;
      (byFile[path.relative(test['file'] as String, from: _packageFolder)] ??=
              [])
          .add(test);
    }
    if (_report.existsSync()) _report.deleteSync();
    int milliseconds(Map<String, dynamic> test) => (test['ms'] as num).round();
    return _Outcome(
      exitCode: exitCode,
      files: [
        for (final MapEntry(key: file, value: tests) in byFile.entries)
          TimedTestFile(
            file: file,
            length: Duration(
              milliseconds: tests.fold(
                0,
                (sum, test) => sum + milliseconds(test),
              ),
            ),
            slowestTest:
                tests.reduce(
                      (a, b) => milliseconds(b) > milliseconds(a) ? b : a,
                    )['name']
                    as String?,
            slowestTestRun: Duration(
              milliseconds: tests.map(milliseconds).reduce(max),
            ),
          ),
      ],
    );
  }

  /// A command that reruns [failures] alone, so that fixing one does not repeat
  /// its whole file.
  String? _rerunCommand(List<CheckFailure> failures) {
    final Set<String?> files = {for (final failure in failures) failure.file};
    if (failures.isEmpty || failures.length > 5 || files.contains(null)) {
      return null;
    }
    final String names = failures
        .map(
          (failure) => failure.name.replaceAllMapped(
            RegExp(r'[.*+?^${}()|[\]\\]'),
            (match) => '\\${match[0]}',
          ),
        )
        .join('|');
    final quoted = "'${'^($names)\$'.replaceAll("'", r"'\''")}'";
    return '${path.join(workbenchRoot, 'scripts', 'timed_test')} '
        '${files.join(' ')} --name $quoted';
  }
}
