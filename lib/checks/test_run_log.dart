import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:path/path.dart' as path;

import 'slow_checks.dart';
import 'timed_test_run_record.dart';

/// The timed test runs on this Mac, and the ones going on now.
class const TestRunLog(final Directory folder) {
  factory onThisMac() => TestRunLog(
    Directory(
      path.join(Platform.environment['HOME']!, '.claude', 'test-times'),
    ),
  );

  static const _period = Duration(days: 7);

  /// Side-by-side suites are listed once they cost this much in [_period].
  static const _sideBySideListedFrom = Duration(minutes: 1);

  Future<SlowChecks> readSlowChecks({DateTime? now}) async {
    final DateTime since = (now ?? clock.now()).subtract(_period);
    final List<TimedTestRun> runs = await runsSince(since);
    final ProcessResult load = await Process.run('/usr/sbin/sysctl', [
      '-n',
      'vm.loadavg',
    ]);
    final List<TimedTestRun> calmRuns = runs
        .where(
          (run) => !run.isOverloaded(coreCount: Platform.numberOfProcessors),
        )
        .toList();
    return SlowChecks(
      ranked: _ranked(runs, calmRuns: calmRuns),
      costliestSuite: _costliestSuite(calmRuns),
      // Printed as `{ 1.93 2.10 2.31 }`: the past 1, 5 and 15 minutes.
      loadAverage: double.parse((load.stdout as String).split(' ')[1]),
      coreCount: Platform.numberOfProcessors,
      testRunsNow: await _countRunning(),
    );
  }

  /// Those that ended after [since], oldest first.
  Future<List<TimedTestRun>> runsSince(DateTime since) async {
    if (!await folder.exists()) return [];
    final runs = <TimedTestRun>[];
    await for (final entry in folder.list()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      final TimedTestRun run;
      try {
        run = TimedTestRun.fromJson(
          jsonDecode(await entry.readAsString()) as Map<String, dynamic>,
        );
      } on FormatException {
        continue;
      } on PathNotFoundException {
        continue;
      }
      if (run.endedAt.isAfter(since)) runs.add(run);
    }
    return runs..sort((a, b) => a.endedAt.compareTo(b.endedAt));
  }

  /// Test files are judged by [calmRuns] alone. Suites beside each other are
  /// counted in all [runs], since that is when they overload the Mac.
  List<SlowCheck> _ranked(
    List<TimedTestRun> runs, {
    required List<TimedTestRun> calmRuns,
  }) {
    // Oldest first, as [calmRuns] are.
    final timings = <(String, String), List<TimedTestFile>>{};
    for (final run in calmRuns) {
      for (final file in run.files) {
        (timings[(run.project, file.file)] ??= []).add(file);
      }
    }
    final List<TimedTestRun> wholeRuns = runs
        .where((run) => run.isWholeSuite)
        .toList();
    final List<Duration> sharedTimes = wholeRuns
        .map((run) => run.timeBeside(wholeRuns))
        .where((shared) => shared > Duration.zero)
        .toList();
    final Duration sharedTotal = sharedTimes.fold(
      Duration.zero,
      (total, shared) => total + shared,
    );
    return <SlowCheck>[
      for (final MapEntry(:key, value: fileTimings) in timings.entries)
        if (_typicalLength(fileTimings) > SlowTestFile.slowFrom)
          SlowTestFile(
            project: key.$1,
            file: key.$2,
            typicalRun: _typicalLength(fileTimings),
            slowestTest: fileTimings.last.slowestTest,
            slowestTestRun: fileTimings.last.slowestTestRun,
            weekTotal: fileTimings.fold(
              Duration.zero,
              (total, timing) => total + timing.length,
            ),
          ),
      if (sharedTotal >= _sideBySideListedFrom)
        WholeSuitesSideBySide(
          overlappedRuns: sharedTimes.length,
          wholeRuns: wholeRuns.length,
          weekTotal: sharedTotal,
        ),
    ]..sort((a, b) => b.weekTotal.compareTo(a.weekTotal));
  }

  /// The median length of the last [SlowTestFile.typicalOfRuns] of
  /// [fileTimings].
  Duration _typicalLength(List<TimedTestFile> fileTimings) {
    final List<Duration> lengths =
        fileTimings.reversed
            .take(SlowTestFile.typicalOfRuns)
            .map((timing) => timing.length)
            .toList()
          ..sort();
    return (lengths[(lengths.length - 1) ~/ 2] +
            lengths[lengths.length ~/ 2]) ~/
        2;
  }

  WholeSuiteRun? _costliestSuite(List<TimedTestRun> runs) {
    final totals = <String, Duration>{};
    final latest = <String, Duration>{};
    for (final run in runs.where((run) => run.isWholeSuite)) {
      totals[run.project] = (totals[run.project] ?? Duration.zero) + run.length;
      latest[run.project] = run.length;
    }
    if (totals.isEmpty) return null;
    final String project = totals.entries
        .reduce((a, b) => a.value >= b.value ? a : b)
        .key;
    return WholeSuiteRun(project: project, length: latest[project]!);
  }

  /// A run that was killed leaves its marker behind, so only live processes
  /// count.
  Future<int> _countRunning() async {
    final running = Directory(path.join(folder.path, 'running'));
    if (!await running.exists()) return 0;
    final List<String> processIds = await running
        .list()
        .map((marker) => path.basename(marker.path))
        .toList();
    if (processIds.isEmpty) return 0;
    final ProcessResult alive = await Process.run('/bin/ps', [
      '-o',
      'pid=',
      '-p',
      processIds.join(','),
    ]);
    return const LineSplitter().convert(alive.stdout as String).length;
  }
}
