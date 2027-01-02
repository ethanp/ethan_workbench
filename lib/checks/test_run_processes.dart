import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../release_train/exclusive_file_lock.dart';
import '../tooling/this_process.dart';
import 'test_temp_files.dart';
import 'test_temp_folders.dart';

/// What a test run owns, its processes and its temp folder, and ending them. The
/// runner holds its
/// marker file locked for as long as it lives, and names that file in the
/// environment of what it starts, which every process below inherits. A process
/// that names a marker nobody holds has therefore been left behind. Having no
/// parent says nothing: the Workbench daemon is itself a `flutter test` without
/// one.
class const TestRunProcesses() {
  static const markerVariable = 'WORKBENCH_TEST_RUN';
  static final _namedMarker = RegExp(
    '(?:^| )$markerVariable=(.*?/running/\\d+)(?= |\$)',
  );
  static const _timeToStop = Duration(seconds: 3);

  /// Each process's id and the rest of its `ps` row, without the `ps` itself.
  Future<List<(int, String)>> _listed(List<String> arguments) async {
    final Process ps = await Process.start('/bin/ps', [
      '-A',
      '-ww',
      ...arguments,
    ]);
    final Future<String> output = ps.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    ps.stderr.drain<void>().ignore();
    final int exitCode = await ps.exitCode;
    if (exitCode != 0) {
      throw ProcessException('ps', arguments, 'ps failed', exitCode);
    }
    final row = RegExp(r'^\s*(\d+)\s+(.*)$');
    return [
      for (final line in const LineSplitter().convert(await output))
        if (row.firstMatch(line) case final fields?)
          if (int.parse(fields[1]!) != ps.pid)
            (int.parse(fields[1]!), fields[2]!),
    ];
  }

  /// The marker each process of a test run names, by process id.
  Future<Map<int, String>> _markersNamed() async {
    final Map<int, String> commands = {
      for (final (id, command) in await _listed(['-o', 'pid=,command=']))
        id: command,
    };
    final markers = <int, String>{};
    // -E puts the environment after the command. Looking only there keeps an
    // argument that mentions the variable, such as a search for it, from
    // counting.
    for (final (id, rest) in await _listed(['-E', '-o', 'pid=,command='])) {
      final String? command = commands[id];
      if (command == null || !rest.startsWith(command)) continue;
      final String? marker = _namedMarker.firstMatch(
        rest.substring(command.length),
      )?[1];
      if (marker != null) markers[id] = marker;
    }
    return markers;
  }

  /// [roots] and every process below them, without this one.
  Future<List<int>> _withDescendants(Iterable<int> roots) async {
    final parents = [
      for (final (id, parent) in await _listed(['-o', 'pid=,ppid=']))
        (id, int.parse(parent.trim())),
    ];
    final family = [...roots];
    final known = {...roots};
    for (var at = 0; at < family.length; at++) {
      for (final (id, parent) in parents) {
        if (parent == family[at] && known.add(id)) family.add(id);
      }
    }
    return family..remove(pid);
  }

  /// Asks them to stop, and kills those still running after [_timeToStop].
  Future<void> _end(List<int> processIds) async {
    for (final processId in processIds) {
      Process.killPid(processId);
    }
    final deadline = DateTime.now().add(_timeToStop);
    while (processIds.any(isProcessAlive) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    // Listed again for what was started meanwhile.
    for (final processId in await _withDescendants(
      processIds.where(isProcessAlive),
    )) {
      Process.killPid(processId, ProcessSignal.sigkill);
    }
  }

  Future<bool> _isHeld(String marker) async {
    if (!File(marker).existsSync()) return false;
    final ExclusiveFileLock? lock = ExclusiveFileLock.tryTake(marker);
    await lock?.release();
    return lock == null;
  }

  void _delete(String marker) {
    try {
      File(marker).deleteSync();
    } on PathNotFoundException {
      // Another run's sweep got there first.
    }
  }

  /// Ends the processes that runs whose runner is gone have left, then removes
  /// the temp folders of those noted in [testTimesFolder]. A run is taken for
  /// dead only once this holds its marker, which also keeps two sweeps apart.
  Future<LeftByDeadRuns> endAbandoned({required String testTimesFolder}) async {
    // Listed before the markers are tried: a runner locks its marker before it
    // starts anything.
    final Map<int, String> markers = await _markersNamed();
    final locks = <String, ExclusiveFileLock?>{};
    for (final marker in {
      ...markers.values,
      ...TestTempFolders(testTimesFolder).markers(),
    }) {
      // A test of the runner deletes its whole scratch home.
      final bool canBeHeld = File(marker).parent.existsSync();
      final ExclusiveFileLock? lock = canBeHeld
          ? ExclusiveFileLock.tryTake(marker)
          : null;
      if (!canBeHeld || lock != null) locks[marker] = lock;
    }
    final left = <String, (TestTempFolder, int)>{};
    for (final marker in locks.keys) {
      final TestTempFolder? folder = TestTempFolders.ofMarker(marker)
          .of(marker);
      if (folder != null) left[marker] = (folder, await folder.measureBytes());
    }
    final List<int> processIds = await _withDescendants([
      for (final MapEntry(key: processId, value: marker) in markers.entries)
        if (locks.containsKey(marker)) processId,
    ]);
    if (processIds.isNotEmpty) await _end(processIds);
    final deadRuns = <DeadTestRun>[];
    for (final MapEntry(key: marker, value: lock) in locks.entries) {
      if (left[marker] case (final folder, final bytes)?) {
        final DeadTestRun? removed = await TestTempFolders.ofMarker(marker)
            .removeOfDead(folder, death: TestRunDeath.runnerGone, bytes: bytes);
        if (removed != null) deadRuns.add(removed);
      }
      _delete(marker);
      await lock?.release();
    }
    return LeftByDeadRuns(processCount: processIds.length, deadRuns: deadRuns);
  }

  /// What the runs noted in [testTimesFolder] hold in the temp directory now.
  Future<TestTempFiles> readTempFiles({required String testTimesFolder}) async {
    final folders = TestTempFolders(testTimesFolder);
    final ongoing = <OngoingTestTempFolder>[];
    var notYetRemovedBytes = 0;
    for (final marker in folders.markers()) {
      final bool isHeld = await _isHeld(marker);
      final TestTempFolder? tempFolder = folders.of(marker);
      if (tempFolder == null) continue;
      final int bytes = await tempFolder.measureBytes();
      if (!isHeld) {
        notYetRemovedBytes += bytes;
        continue;
      }
      ongoing.add(
        OngoingTestTempFolder(
          project: tempFolder.owner.project,
          startedAt: tempFolder.startedAt,
          bytes: bytes,
          isForTrain: tempFolder.owner.isForTrain,
          feedbackIds: tempFolder.owner.feedbackIds,
        ),
      );
    }
    return TestTempFiles(
      ongoing: ongoing..sort((a, b) => a.startedAt.compareTo(b.startedAt)),
      notYetRemovedBytes: notYetRemovedBytes,
      deadRuns: folders.deadRuns(),
    );
  }

  /// Takes [marker] for the run this process is about to start, and makes its
  /// temp folder.
  Future<HeldTestRun> hold(String marker, {required TestRunOwner owner}) async {
    // Another run may be trying the lock of a marker an earlier process left
    // here.
    final ExclusiveFileLock lock = await ExclusiveFileLock.take(marker);
    final folders = TestTempFolders.ofMarker(marker);
    // Of a dead run whose process had the same id.
    if (folders.of(marker) case final left?) {
      await folders.removeOfDead(
        left,
        death: TestRunDeath.runnerGone,
        bytes: await left.measureBytes(),
      );
    }
    final TestTempFolder tempFolder = folders.create(marker, owner);
    return HeldTestRun._(marker, tempFolder.folder.path, (death) async {
      final int? bytes = death == null ? null : await tempFolder.measureBytes();
      final Map<int, String> named = await _markersNamed();
      // The system's own tools hide their environment, so those are found as
      // descendants.
      await _end(
        await _withDescendants([
          pid,
          for (final MapEntry(key: processId, value: namedByProcess)
              in named.entries)
            if (namedByProcess == marker) processId,
        ]),
      );
      death == null
          ? await tempFolder.remove()
          : await folders.removeOfDead(tempFolder, death: death, bytes: bytes!);
      _delete(marker);
      await lock.release();
    });
  }
}

/// What a sweep found of runs whose runner was gone, and ended or removed.
class const LeftByDeadRuns({
  required final int processCount,
  required final List<DeadTestRun> deadRuns,
}) {
  /// What was done about it, a line each.
  List<String> get log => [
    if (processCount > 0)
      'Ended $processCount processes left by an earlier test run.',
    for (final run in deadRuns)
      'Removed ${(run.bytes / (1 << 20)).round()} MB of temp files left by a test run '
          'of ${run.project} that died.',
  ];
}

/// A run whose processes this one owns. Start them with [environment], which
/// makes [_tempFolder] their temp directory.
class HeldTestRun._(
  final String marker,
  final String _tempFolder,
  final Future<void> Function(TestRunDeath? death) _endAll,
) {
  Future<void>? _ending;

  Map<String, String> get environment => {
    TestRunProcesses.markerVariable: marker,
    'TMPDIR': _tempFolder,
  };

  /// Stops everything it started and removes its temp folder and the marker.
  /// Given a [death], keeps that it died of it. Only the first call counts.
  Future<void> end({TestRunDeath? death}) => _ending ??= _endAll(death);
}
