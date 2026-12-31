import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../release_train/exclusive_file_lock.dart';
import '../tooling/this_process.dart';

/// Which processes a test run owns, and ending them. The runner holds its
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

  /// Ends what runs whose runner is gone have left; returns how many processes.
  Future<int> endAbandoned() async {
    // Listed before the markers are tried: a runner locks its marker before it
    // starts anything.
    final Map<int, String> markers = await _markersNamed();
    final abandoned = <String>{};
    for (final marker in {...markers.values}) {
      if (!await _isHeld(marker)) abandoned.add(marker);
    }
    final List<int> left = [
      for (final MapEntry(key: processId, value: marker) in markers.entries)
        if (abandoned.contains(marker)) processId,
    ];
    if (left.isEmpty) return 0;
    final List<int> processIds = await _withDescendants(left);
    await _end(processIds);
    abandoned.forEach(_delete);
    return processIds.length;
  }

  /// Takes [marker] for the run this process is about to start.
  Future<HeldTestRun> hold(String marker) async {
    // Another run may be trying the lock of a marker an earlier process left
    // here.
    final ExclusiveFileLock lock = await ExclusiveFileLock.take(marker);
    return HeldTestRun._(marker, () async {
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
      _delete(marker);
      await lock.release();
    });
  }
}

/// A run whose processes this one owns. Start them with [environment].
class HeldTestRun._(
  final String marker,
  final Future<void> Function() _endAll,
) {
  Future<void>? _ending;

  Map<String, String> get environment => {
    TestRunProcesses.markerVariable: marker,
  };

  /// Stops everything it started and removes the marker.
  Future<void> end() => _ending ??= _endAll();
}
