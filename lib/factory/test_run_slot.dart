import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;

import '../release_train/exclusive_file_lock.dart';
import '../tooling/this_process.dart';
import 'factory_hold.dart';
import 'factory_report.dart';

/// Lets only so many test runs work at once across every session. A slot is a
/// locked file, so a killed run never leaves one taken.
///
/// The release train goes first, as every waiting ship is behind it: its runs
/// never wait, and while one is under way sessions have one slot fewer.
///
/// Each session's run also says in `test-runs/` whether it holds a slot or
/// waits for one, which is what the Factory shows under Testing.
class TestRunSlots(
  final String folder, {
  final int count = FactoryHold.testRunsAtOnce,

  /// The most sessions' runs that may work at once just now, if fewer than
  /// [count]: asked at each try.
  final int Function()? atOnceNow,
  final Duration retry = const Duration(seconds: 2),
}) {
  static int _recordsMade = 0;

  String get _trainRuns => path.join(folder, 'test-run-train');

  Directory get _records => Directory(path.join(folder, 'test-runs'));

  /// The feedback copy [folderInIt] is in, such as `copy_1a2b3c4d`, or null.
  static String? copyOf(String folderInIt) =>
      RegExp(r'\.feedback_copies/(copy_[^/]+)').firstMatch(folderInIt)?[1];

  /// The start of each feedback id that works in the copy: it may hold several.
  static List<String> feedbackIdsIn(String copiesFolder, String copy) {
    final copies = Directory(copiesFolder);
    if (!copies.existsSync()) return [];
    return [
      for (final entry in copies.listSync(followLinks: false))
        if (entry is Link && entry.targetSync() == copy)
          ...path.basename(entry.path).split('_'),
    ];
  }

  /// Resolves once a slot is free, at once for the train. Release the lock to
  /// give it back.
  Future<TestRunSlot> take({
    required bool isForTrain,
    required String runFolder,

    /// The Claude Code session the run is of, if one started it.
    String? sessionId,
    void Function(String line) log = print,
  }) async {
    Directory(folder).createSync(recursive: true);
    if (isForTrain) {
      // Waiting only outlasts a session looking whether it is held.
      ExclusiveFileLock? trainRun;
      while ((trainRun = ExclusiveFileLock.tryTake(
            _trainRuns,
            isShared: true,
          )) ==
          null) {
        await Future<void>.delayed(retry);
      }
      return TestRunSlot(trainRun!, null);
    }
    final record = File(
      path.join(_records.path, '$pid-${_recordsMade++}.json'),
    );
    void say({required bool isWaiting}) {
      _records.createSync(recursive: true);
      File('${record.path}.new')
        ..writeAsStringSync(
          jsonEncode({
            'pid': pid,
            'copy': copyOf(runFolder),
            'session': sessionId,
            'isWaiting': isWaiting,
          }),
        )
        ..renameSync(record.path);
    }

    for (var attempt = 0; ; attempt++) {
      final ExclusiveFileLock? probe = ExclusiveFileLock.tryTake(_trainRuns);
      await probe?.release();
      final int free = probe != null ? count : count - 1;
      final int usable = min(free, atOnceNow?.call() ?? count);
      for (var slot = 1; slot <= usable; slot++) {
        final ExclusiveFileLock? lock = ExclusiveFileLock.tryTake(
          path.join(folder, 'test-run-slot-$slot'),
        );
        if (lock == null) continue;
        say(isWaiting: false);
        return TestRunSlot(lock, record);
      }
      if (attempt == 0) {
        log(
          probe != null
              ? 'Waiting: as many test runs as may work at once ($usable) are '
                    'already under way.'
              : 'Waiting: the release train is testing.',
        );
        say(isWaiting: true);
      }
      await Future<void>.delayed(retry);
    }
  }

  /// The sessions' test runs. Forgets what a killed run left behind.
  List<TestRun> underWay(String activeRoot) {
    if (!_records.existsSync()) return [];
    final runs = <TestRun>[];
    for (final entry in _records.listSync()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      final Map<String, dynamic> record;
      try {
        record = jsonDecode(entry.readAsStringSync()) as Map<String, dynamic>;
      } on PathNotFoundException {
        // The run ended between the listing and the read.
        continue;
      }
      if (!isProcessAlive(record['pid'] as int)) {
        entry.deleteSync();
        continue;
      }
      final copy = record['copy'] as String?;
      runs.add(
        TestRun(
          feedbackIds: copy == null
              ? const []
              : feedbackIdsIn(path.join(activeRoot, '.feedback_copies'), copy),
          isWaiting: record['isWaiting'] as bool,
          sessionId: record['session'] as String?,
        ),
      );
    }
    return runs;
  }
}

/// A slot a test run holds until it releases it.
class const TestRunSlot(final ExclusiveFileLock _lock, final File? _record) {
  Future<void> release() async {
    if (_record?.existsSync() ?? false) _record!.deleteSync();
    await _lock.release();
  }
}
