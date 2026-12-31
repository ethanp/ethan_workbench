import 'dart:convert';

import 'package:path/path.dart' as path;

import '../release_train/check_failure.dart';
import 'timed_test_run_record.dart';

/// A test the JSON reporter has started and not finished.
class const UnfinishedTest({
  required final String name,
  required final String? file,
});

/// How far along a test file of a run is: `running` until all its tests are
/// done, then `passed` or `failed`.
class const TestFileProgress({
  required final String state,

  /// Counted from the run's start.
  required final int startedMs,
  final int? ms,
});

/// What the lines of Flutter's JSON reporter say of a run, which may still be
/// under way. File names are relative to [packageFolder]. [bundles] gives the
/// test files each bundle file holds.
class FlutterTestReport(
  String report, {
  required final String packageFolder,
  final Map<String, List<String>> bundles = const {},
}) {
  /// What a test printed is kept up to this many characters.
  static const _keptPrintedLength = 20000;
  static const _exceptionBanner = '══╡ EXCEPTION';

  final List<Map<String, dynamic>> _events = [
    for (final line in const LineSplitter().convert(report))
      // The last line of a run stopped or under way may be half written.
      if (line.startsWith('{') && line.endsWith('}'))
        jsonDecode(line) as Map<String, dynamic>,
  ];

  String _relative(String file) => path.relative(file, from: packageFolder);

  late final Map<int, String> _suiteFiles = {
    for (final event in _events)
      if (event['type'] == 'suite')
        (event['suite'] as Map<String, dynamic>)['id'] as int: _relative(
          (event['suite'] as Map<String, dynamic>)['path'] as String,
        ),
  };

  late final Map<int, String> _groupNames = {
    for (final event in _events)
      if (event['type'] == 'group')
        (event['group'] as Map<String, dynamic>)['id'] as int:
            (event['group'] as Map<String, dynamic>)['name'] as String? ?? '',
  };

  /// The test files a test may be in, which is one unless a bundle failed as a
  /// whole, and its name within its file.
  (List<String>, String) _filesAndName(
    int suiteId,
    List<dynamic> groupIds,
    String name,
  ) {
    final String suite = _suiteFiles[suiteId]!;
    final List<String>? bundled = bundles[suite];
    if (bundled == null) return ([suite], name);
    // The outermost group has no name; the one inside it is the file's.
    final String? file = groupIds.length > 1 ? _groupNames[groupIds[1]] : null;
    if (file == null) return (bundled, name);
    return ([file], name.substring(file.length + 1));
  }

  late final _Spans _spans = _Spans.of(this);

  /// Each file's time.
  List<TimedTestFile> get files => _spans.files;

  /// The files that did not pass.
  Set<String> get failedFiles => _spans.failedFiles;

  /// The files all of whose tests are done, passed or not. One the run ended
  /// before, in or without starting it, is not among them.
  Set<String> get finishedFiles => _spans.finishedFiles;

  /// Of the files begun, how far along each is.
  Map<String, TestFileProgress> get progress => _spans.progress;

  /// By id. Loading a file is compiling it, which may rightly take long, so it
  /// is not among them.
  Map<int, UnfinishedTest> get unfinishedTests {
    final unfinished = <int, UnfinishedTest>{};
    for (final event in _events) {
      if (event['type'] == 'testDone') unfinished.remove(event['testID']);
      if (event['type'] != 'testStart') continue;
      final test = event['test'] as Map<String, dynamic>;
      final name = test['name'] as String;
      if (name.startsWith('loading ')) continue;
      unfinished[test['id'] as int] = UnfinishedTest(
        name: name,
        file: _suiteFiles[test['suiteID']],
      );
    }
    return unfinished;
  }

  /// The failing tests. [unfinishedError], when the run was stopped, is what to
  /// say of the tests whose ids are in [unfinishedIds].
  List<CheckFailure> failures({
    Iterable<int> unfinishedIds = const [],
    String unfinishedError = '',
  }) {
    final tests = <int, _TestOutput>{};
    for (final event in _events) {
      if (event['type'] == 'testStart') {
        final test = event['test'] as Map<String, dynamic>;
        final (List<String> files, String name) = _filesAndName(
          test['suiteID'] as int,
          test['groupIDs'] as List<dynamic>? ?? const [],
          test['name'] as String,
        );
        tests[test['id'] as int] = _TestOutput(
          name,
          files.length == 1 ? files.single : _suiteFiles[test['suiteID']]!,
        );
      }
      final _TestOutput? test = tests[event['testID']];
      if (event['type'] == 'print') test?.printed.add('${event['message']}');
      if (event['type'] == 'error') {
        test?.errors.add('${event['error']}');
        test?.stacks.add('${event['stackTrace'] ?? ''}');
      }
    }
    for (final id in unfinishedIds) {
      tests[id]?.errors.add(unfinishedError);
    }
    return [
      for (final test in tests.values)
        if (test.errors.isNotEmpty)
          CheckFailure(
            // A file that does not compile fails as the test of loading it.
            name: test.name.startsWith('loading ')
                ? 'loading ${test.file}'
                : test.name,
            file: test.file,
            error: test.errors.join('\n'),
            stack: test.stacks.where((stack) => stack.isNotEmpty).join('\n'),
            printed: _keptPrinted(test.printed),
          ),
    ];
  }

  /// A widget test's error only says to see what was printed, where its
  /// exception is, so from that on; without one, the end.
  String _keptPrinted(List<String> messages) {
    final String printed = messages.join('\n');
    final int exception = printed.indexOf(_exceptionBanner);
    if (exception < 0) {
      return printed.length <= _keptPrintedLength
          ? printed
          : printed.substring(printed.length - _keptPrintedLength);
    }
    return printed.substring(
      exception,
      (exception + _keptPrintedLength).clamp(0, printed.length),
    );
  }
}

class _TestOutput(final String name, final String file) {
  final List<String> errors = [];
  final List<String> stacks = [];
  final List<String> printed = [];
}

class _FileSpan(var int startedAt, var int endedAt) {
  String? slowestTest;
  int slowestTestMs = -1;
}

class _Spans._(
  final List<TimedTestFile> files,
  final Set<String> failedFiles,
  final Set<String> finishedFiles,
  final Map<String, TestFileProgress> progress,
) {
  factory of(FlutterTestReport report) {
    final unfinished = <int, Map<String, dynamic>>{};
    final startTimes = <int, int>{};
    final spans = <String, _FileSpan>{};
    final failedFiles = <String>{};
    // By file: the tests it holds and those done.
    final testCounts = <String, int>{};
    final doneCounts = <String, int>{};
    final startedTimes = <String, int>{};
    final doneTimes = <String, int>{};
    // The unnamed group around each suite.
    final rootGroups = <int>{};

    (List<String>, String) filesAndName(Map<String, dynamic> test) =>
        report._filesAndName(
          test['suiteID'] as int,
          test['groupIDs'] as List<dynamic>? ?? const [],
          test['name'] as String,
        );

    for (final event in report._events) {
      if (event['type'] == 'group') {
        final group = event['group'] as Map<String, dynamic>;
        final name = group['name'] as String? ?? '';
        final String? suite = report._suiteFiles[group['suiteID']];
        final bool isBundle = report.bundles.containsKey(suite);
        final testCount = group['testCount'] as int?;
        if (group['parentID'] == null) {
          rootGroups.add(group['id'] as int);
          if (!isBundle && suite != null && testCount != null) {
            testCounts[suite] = testCount;
          }
        } else if (isBundle &&
            rootGroups.contains(group['parentID']) &&
            testCount != null) {
          testCounts[name] = testCount;
        }
      }
      if (event['type'] == 'testStart') {
        final test = event['test'] as Map<String, dynamic>;
        final int time = event['time'] as int? ?? 0;
        unfinished[test['id'] as int] = test;
        startTimes[test['id'] as int] = time;
        if (!(test['name'] as String).startsWith('loading ')) {
          final (List<String> ofTest, _) = filesAndName(test);
          if (ofTest.length == 1) {
            startedTimes.putIfAbsent(ofTest.single, () => time);
          }
        }
      }
      if (event['type'] != 'testDone') continue;
      final Map<String, dynamic> test = unfinished.remove(event['testID'])!;
      final int startedAt = startTimes[event['testID']]!;
      final int time = event['time'] as int? ?? 0;
      final (List<String> ofTest, String name) = filesAndName(test);
      if (event['result'] != 'success') failedFiles.addAll(ofTest);
      final bool isHidden = event['hidden'] == true;
      if (!isHidden && ofTest.length == 1) {
        doneCounts[ofTest.single] = (doneCounts[ofTest.single] ?? 0) + 1;
        doneTimes[ofTest.single] = time;
      }
      // Loading a file is compiling it, which is shared with the other files.
      if ((test['name'] as String).startsWith('loading ') ||
          ofTest.length != 1) {
        continue;
      }
      final _FileSpan span = spans[ofTest.single] ??= _FileSpan(
        startedAt,
        time,
      );
      if (startedAt < span.startedAt) span.startedAt = startedAt;
      if (time > span.endedAt) span.endedAt = time;
      if (!isHidden && time - startedAt > span.slowestTestMs) {
        span
          ..slowestTest = name
          ..slowestTestMs = time - startedAt;
      }
    }
    // A test the run ended under, as a stuck one is.
    for (final test in unfinished.values) {
      failedFiles.addAll(filesAndName(test).$1);
    }
    final Set<String> finishedFiles = {
      for (final MapEntry(key: file, value: testCount) in testCounts.entries)
        if ((doneCounts[file] ?? 0) >= testCount) file,
    };
    return _Spans._(
      [
        for (final MapEntry(key: file, value: span) in spans.entries)
          TimedTestFile(
            file: file,
            length: Duration(milliseconds: span.endedAt - span.startedAt),
            slowestTest: span.slowestTest,
            slowestTestRun: Duration(milliseconds: span.slowestTestMs),
          ),
      ],
      failedFiles,
      finishedFiles,
      {
        for (final MapEntry(key: file, value: startedMs)
            in startedTimes.entries)
          file: _progressOf(
            startedMs,
            isDone: finishedFiles.contains(file),
            hasFailed: failedFiles.contains(file),
            doneAt: doneTimes[file],
          ),
      },
    );
  }

  static TestFileProgress _progressOf(
    int startedMs, {
    required bool isDone,
    required bool hasFailed,
    required int? doneAt,
  }) => TestFileProgress(
    state: hasFailed ? 'failed' : (isDone ? 'passed' : 'running'),
    startedMs: startedMs,
    ms: isDone ? doneAt! - startedMs : null,
  );
}
