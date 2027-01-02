import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'test_temp_files.dart';

/// Whose test run a temp folder is.
class const TestRunOwner({
  required final String project,
  final List<String> feedbackIds = const [],
  final bool isForTrain = false,
});

/// The temp folder of one test run, as its record names it. Everything the run
/// writes to the temp directory lands in it, since it is the run's TMPDIR.
class const TestTempFolder._(
  final File _record, {
  required final Directory folder,
  required final TestRunOwner owner,
  required final DateTime startedAt,
}) {
  /// What it holds now. Files that go meanwhile are not counted.
  Future<int> measureBytes() async {
    var bytes = 0;
    try {
      await for (final entry
          in folder
              .list(recursive: true, followLinks: false)
              .handleError(
                (_) {},
                test: (error) => error is FileSystemException,
              )) {
        if (entry is! File) continue;
        final FileStat stats = await entry.stat();
        if (stats.type != FileSystemEntityType.notFound) bytes += stats.size;
      }
    } on FileSystemException {
      // The run removed it just now.
    }
    return bytes;
  }

  /// Deletes the folder, then the record of it. Call it only while holding the
  /// run's marker, with the run's processes ended. False when the folder could
  /// not go: its record stays, so that the next sweep tries again.
  Future<bool> remove() async {
    for (var attempt = 0; await folder.exists(); attempt++) {
      if (attempt == 3) return false;
      try {
        await folder.delete(recursive: true);
      } on FileSystemException {
        // A test may leave a folder it made read-only.
        await Process.run('/bin/chmod', ['-R', 'u+rwX', folder.path]);
      }
    }
    if (await _record.exists()) await _record.delete();
    return true;
  }
}

/// The temp folders of the timed test runs that note their times in
/// [testTimesFolder]. A run's record stands from its start until its folder is
/// gone. Whether the run still uses the folder is not known here: the lock on
/// its marker, `running/<pid>`, says so (`TestRunProcesses`).
class const TestTempFolders(final String testTimesFolder) {
  /// Of the run that [marker] is of.
  new ofMarker(String marker) : this(path.dirname(path.dirname(marker)));

  static const _deadRunsKeptFor = Duration(days: 7);

  Directory get _records =>
      Directory(path.join(testTimesFolder, 'temp-folders'));

  Directory get _deadRuns => Directory(path.join(testTimesFolder, 'dead-runs'));

  File _recordOf(String marker) =>
      File(path.join(_records.path, '${path.basename(marker)}.json'));

  /// Makes the folder of the run that holds [marker].
  TestTempFolder create(String marker, TestRunOwner owner) {
    _records.createSync(recursive: true);
    final Directory folder = Directory.systemTemp.createTempSync('test_run_');
    final startedAt = DateTime.now();
    final File record = _recordOf(marker);
    // Renamed into place, so that no reader finds it half written.
    File('${record.path}.new')
      ..writeAsStringSync(
        jsonEncode({
          'folder': folder.path,
          'project': owner.project,
          'feedbackIds': owner.feedbackIds,
          'isForTrain': owner.isForTrain,
          'startedAt': startedAt.millisecondsSinceEpoch,
        }),
      )
      ..renameSync(record.path);
    return TestTempFolder._(
      record,
      folder: folder,
      owner: owner,
      startedAt: startedAt,
    );
  }

  /// The markers of all runs with a folder, whether going on or dead.
  List<String> markers() => [
    if (_records.existsSync())
      for (final record in _records.listSync())
        if (record.path.endsWith('.json'))
          path.join(
            testTimesFolder,
            'running',
            path.basenameWithoutExtension(record.path),
          ),
  ];

  /// Null when the run has none, or removed it.
  TestTempFolder? of(String marker) {
    final File record = _recordOf(marker);
    final Map<String, dynamic> noted;
    try {
      noted = jsonDecode(record.readAsStringSync()) as Map<String, dynamic>;
    } on PathNotFoundException {
      return null;
    }
    return TestTempFolder._(
      record,
      folder: Directory(noted['folder'] as String),
      owner: TestRunOwner(
        project: noted['project'] as String,
        feedbackIds: (noted['feedbackIds'] as List<dynamic>).cast<String>(),
        isForTrain: noted['isForTrain'] as bool,
      ),
      startedAt: DateTime.fromMillisecondsSinceEpoch(noted['startedAt'] as int),
    );
  }

  /// Removes the folder of a run that died of [death], and keeps for 7 days
  /// that it did. [bytes] is what the folder held before the run's processes
  /// were ended, as Flutter may then have emptied it. The conditions of
  /// [TestTempFolder.remove] apply. Null when the folder could not go.
  Future<DeadTestRun?> removeOfDead(
    TestTempFolder left, {
    required TestRunDeath death,
    required int bytes,
  }) async {
    final deadRun = DeadTestRun(
      project: left.owner.project,
      startedAt: left.startedAt,
      bytes: bytes,
      death: death,
    );
    if (!await left.remove()) return null;
    _deadRuns.createSync(recursive: true);
    File(
      path.join(
        _deadRuns.path,
        '${left.startedAt.millisecondsSinceEpoch}-'
        '${path.basename(left._record.path)}',
      ),
    ).writeAsStringSync(jsonEncode(deadRun.toJson()));
    return deadRun;
  }

  /// Those that began in the past 7 days, newest first. Forgets the others.
  List<DeadTestRun> deadRuns() {
    if (!_deadRuns.existsSync()) return [];
    final DateTime keptSince = DateTime.now().subtract(_deadRunsKeptFor);
    final deadRuns = <DeadTestRun>[];
    for (final entry in _deadRuns.listSync().whereType<File>()) {
      try {
        final deadRun = DeadTestRun.fromJson(
          jsonDecode(entry.readAsStringSync()) as Map<String, dynamic>,
        );
        deadRun.startedAt.isBefore(keptSince)
            ? entry.deleteSync()
            : deadRuns.add(deadRun);
      } on PathNotFoundException {
        // Another reader forgot it first.
      } on FormatException {
        // Being written.
      }
    }
    return deadRuns..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }
}
