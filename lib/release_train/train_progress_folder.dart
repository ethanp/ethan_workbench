import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'mac_load.dart';
import 'train_check.dart';

/// Where the timing script and the release train keep how long test files took.
String get testTimesFolder =>
    path.join(Platform.environment['HOME']!, '.claude', 'test-times');

/// How far the running release train's checks are, in
/// `.release_train/progress`: by check, `<check>.json` with when it started and
/// ended, and `<check>.tests.jsonl` with its test files, as
/// `agent_work/test_progress_log.mjs` writes them. The times of node test files
/// are kept for 7 days in `~/.claude/test-times/node`, in the shape of the
/// timing script's runs, which covers Flutter's.
class TrainProgressFolder(String trainFolder, {String? timesFolder}) {
  static const _keptFor = Duration(days: 7);

  final String folder = path.join(trainFolder, 'progress');
  final String _timesFolder = timesFolder ?? path.join(testTimesFolder, 'node');

  String _name(TrainCheck check) =>
      '${check.kind.key} ${check.folder}'.replaceAll(RegExp(r'\W+'), '_');

  File _runFile(TrainCheck check) =>
      File(path.join(folder, '${_name(check)}.json'));
  File _testsFile(TrainCheck check) =>
      File(path.join(folder, '${_name(check)}.tests.jsonl'));

  void clear() {
    final progress = Directory(folder);
    if (progress.existsSync()) progress.deleteSync(recursive: true);
  }

  /// Notes the check as running and returns where its test files say how far
  /// they are.
  String start(TrainCheck check) {
    Directory(folder).createSync(recursive: true);
    if (_testsFile(check).existsSync()) _testsFile(check).deleteSync();
    _runFile(check).writeAsStringSync(
      jsonEncode({'startedAt': DateTime.now().millisecondsSinceEpoch}),
    );
    return _testsFile(check).path;
  }

  void end(TrainCheck check, {required bool passed}) {
    _runFile(check).writeAsStringSync(
      jsonEncode({
        ...?runOf(check),
        'endedAt': DateTime.now().millisecondsSinceEpoch,
        'passed': passed,
      }),
    );
    if (check.kind == TrainCheckKind.node) _keepTimes(check);
  }

  /// For a check that failed here and has passed since, without a shown run.
  void notePassed(TrainCheck check) {
    final Map<String, dynamic>? run = runOf(check);
    if (run?['passed'] != false) return;
    _runFile(check).writeAsStringSync(jsonEncode({...run!, 'passed': true}));
  }

  /// Null before the check starts.
  Map<String, dynamic>? runOf(TrainCheck check) => _runFile(check).existsSync()
      ? jsonDecode(_runFile(check).readAsStringSync()) as Map<String, dynamic>
      : null;

  /// What each test file of the check last said, by file.
  Map<String, Map<String, dynamic>> testsOf(TrainCheck check) {
    if (!_testsFile(check).existsSync()) return {};
    final List<String> lines = _testsFile(check).readAsStringSync().split('\n');
    return {
      // The last line may be half written.
      for (final line in lines.take(lines.length - 1))
        if (jsonDecode(line) case final Map<String, dynamic> test)
          test['file'] as String: test,
    };
  }

  void _keepTimes(TrainCheck check) {
    final List<Map<String, Object?>> files = [
      for (final test in testsOf(check).values)
        if (test['state'] == 'passed') {'file': test['file'], 'ms': test['ms']},
    ];
    if (files.isEmpty) return;
    Directory(_timesFolder).createSync(recursive: true);
    final int now = DateTime.now().millisecondsSinceEpoch;
    File(path.join(_timesFolder, '$now-$pid.json')).writeAsStringSync(
      jsonEncode({
        'project': check.folder,
        'endedAt': now,
        'load': oneMinuteLoad(),
        'files': files,
      }),
    );
    for (final file in Directory(_timesFolder).listSync().whereType<File>()) {
      if (DateTime.now().difference(file.lastModifiedSync()) > _keptFor) {
        file.deleteSync();
      }
    }
  }
}
