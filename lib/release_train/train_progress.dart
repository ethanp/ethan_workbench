import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:path/path.dart' as path;

import 'past_run.dart';
import 'train_check.dart';
import 'train_progress_folder.dart';
import 'train_timings.dart';

class const _Range(final double low, final double high) {
  double at({required bool isHigh}) => isHigh ? high : low;

  static double _tenths(double seconds) => (seconds * 10).round() / 10;

  Map<String, double> toJson() => {'low': _tenths(low), 'high': _tenths(high)};
}

class const _Test({
  required final String name,
  required final String state,
  required final int? startedAt,
  required final double? seconds,
  required final double elapsed,
  required final int runs,
  required final _Range? range,
}) {
  bool get isOver => const {'passed', 'flaky', 'failed'}.contains(state);

  Map<String, Object?> toJson() => {
    'name': name,
    'state': state,
    'seconds': ?seconds,
    'runs': runs,
    'startedAt': ?(startedAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            startedAt!,
            isUtc: true,
          ).toIso8601String()),
    'range': range?.toJson(),
  };
}

/// How far the running release train is, test by test, and how long what is
/// left should take, as ranges from past runs.
///
/// A range is the 10th to the 90th percentile of past runs at a load like
/// now's: of a file, or a whole check, the [samplesAtLoad] runs whose load was
/// nearest. Under [fewestRuns] of them there is no range. What is left of a
/// train takes every file at its 10th percentile for the low end and at its
/// 90th for the high one, as a busy Mac slows them all together.
class TrainProgressReading({
  required final TrainTimings timings,

  /// Packages the train checks side by side.
  required final int packagesAtOnce,
  required final TrainProgressFolder progress,
  required final double load,
  final String? timesFolder,
}) {
  static const samplesAtLoad = 20;
  static const fewestRuns = 5;

  /// The test times kept, by `<project> <file>`.
  late final Map<String, List<PastRun>> _times = _readTestTimes(
    timesFolder ?? testTimesFolder,
  );

  static Map<String, List<PastRun>> _readTestTimes(String folder) {
    final Map<String, List<PastRun>> times = {};
    for (final inside in [folder, path.join(folder, 'node')]) {
      final directory = Directory(inside);
      if (!directory.existsSync()) continue;
      for (final file in directory.listSync().whereType<File>()) {
        if (!file.path.endsWith('.json')) continue;
        final Map<String, dynamic> run;
        try {
          run = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        } on Exception {
          // Forgotten or half written while being read.
          continue;
        }
        for (final timed in run['files'] as List<dynamic>) {
          final {'file': file as String, 'ms': ms as num} =
              timed as Map<String, dynamic>;
          times
              .putIfAbsent('${run['project']} $file', () => [])
              .add(
                PastRun(
                  seconds: ms / 1000,
                  load: (run['load'] as num?)?.toDouble(),
                ),
              );
        }
      }
    }
    return times;
  }

  /// Of [sorted], between its two nearest where [share] falls between them.
  static double percentile(List<double> sorted, double share) {
    final double place = (sorted.length - 1) * share;
    final int below = place.floor();
    return sorted[below] +
        (sorted[place.ceil()] - sorted[below]) * (place - below);
  }

  /// Null with too few runs. Runs with no load noted count as at any.
  _Range? _rangeAtLoad(List<PastRun> samples) {
    if (samples.length < fewestRuns) return null;
    double distance(PastRun sample) => ((sample.load ?? load) - load).abs();
    final List<PastRun> byNearness = [...samples]
      ..sort((left, right) => distance(left).compareTo(distance(right)));
    final List<double> nearest = [
      for (final sample in byNearness.take(samplesAtLoad)) sample.seconds,
    ]..sort();
    return _Range(percentile(nearest, 0.1), percentile(nearest, 0.9));
  }

  /// How long a check of test files still takes at one end of the ranges: the
  /// share its unfinished files are of all its files, of what the whole check
  /// took before, but no more than that less the time gone, and never less than
  /// its longest unfinished file.
  double _checkSecondsLeft(
    List<_Test> tests, {
    required double whole,
    required double elapsed,
    required bool isHigh,
  }) {
    final List<double> usual = [
      for (final test in tests)
        if (test.range != null) test.range!.at(isHigh: isHigh),
    ]..sort();
    final double standIn = usual.isEmpty ? 1 : percentile(usual, 0.5);
    var total = 0.0;
    var left = 0.0;
    var longest = 0.0;
    for (final test in tests) {
      final double seconds = test.range?.at(isHigh: isHigh) ?? standIn;
      total += seconds;
      if (test.isOver) continue;
      final double remaining = test.state == 'running'
          ? max(0, seconds - test.elapsed)
          : seconds;
      left += remaining;
      if (test.range != null) longest = max(longest, remaining);
    }
    if (left == 0) return 0;
    return max(longest, min(whole * left / total, max(0, whole - elapsed)));
  }

  ({Map<String, Object?> json, String state, _Range? left}) _step(
    TrainCheck check,
    int now,
  ) {
    final Map<String, dynamic>? run = progress.runOf(check);
    final Map<String, Map<String, dynamic>> noted = progress.testsOf(check);
    final String state = run == null
        ? 'waiting'
        : run['endedAt'] == null
        ? 'running'
        : run['passed'] == true
        ? 'passed'
        : 'failed';
    final bool isOver = state == 'passed' || state == 'failed';
    final double elapsed = run == null
        ? 0
        : ((run['endedAt'] as int? ?? now) - (run['startedAt'] as int)) / 1000;
    final _Range? whole = _rangeAtLoad(timings.passedRunsOf(check.label));
    final List<String> files = check.files ?? const [];
    _Test testOf(String file) {
      final Map<String, dynamic>? test = noted[file];
      final List<PastRun> samples =
          _times['${check.testTimesProject} $file'] ?? const [];
      final int? startedAt = test?['startedAt'] as int?;
      final num? milliseconds = test?['ms'] as num?;
      return _Test(
        name: file,
        // A file a passed check never named ran all the same.
        state: state == 'passed' && test?['state'] != 'flaky'
            ? 'passed'
            : test?['state'] as String? ?? 'waiting',
        startedAt: startedAt,
        seconds: milliseconds == null ? null : milliseconds / 1000,
        elapsed: startedAt == null ? 0 : max(0, (now - startedAt) / 1000),
        runs: samples.length,
        range: _rangeAtLoad(samples),
      );
    }

    final List<_Test> tests = files.isEmpty
        ? [
            _Test(
              name: check.kind.isBuild
                  ? 'flutter build ${check.kind.key.substring('build-'.length)}'
                  : 'flutter analyze',
              state: state,
              startedAt: run?['startedAt'] as int?,
              seconds: isOver ? elapsed : null,
              elapsed: elapsed,
              runs: timings.passedRunsOf(check.label).length,
              range: whole,
            ),
          ]
        : [for (final file in files) testOf(file)];

    _Range? left;
    if (isOver) {
      left = const _Range(0, 0);
    } else if (whole != null) {
      left = files.isEmpty
          ? _Range(max(0, whole.low - elapsed), max(0, whole.high - elapsed))
          : _Range(
              _checkSecondsLeft(
                tests,
                whole: whole.low,
                elapsed: elapsed,
                isHigh: false,
              ),
              _checkSecondsLeft(
                tests,
                whole: whole.high,
                elapsed: elapsed,
                isHigh: true,
              ),
            );
    }
    return (
      state: state,
      left: left,
      json: {
        'kind': check.kind.key,
        'folder': check.folder,
        'label': check.label,
        'state': state,
        'left': left?.toJson(),
        'tests': [for (final test in tests) test.toJson()],
      },
    );
  }

  /// `{steps, left}` of a train running [checks]. `left` is null while some
  /// check has too little history to say.
  Map<String, Object?> of(List<TrainCheck> checks, {int? now}) {
    final int readAt = now ?? clock.now().millisecondsSinceEpoch;
    final steps = [for (final check in checks) _step(check, readAt)];
    // Those begun hold their places, so they are laid out first.
    final List<TrainCheck> begunFirst = [
      for (var index = 0; index < checks.length; index++)
        if (steps[index].state != 'waiting') checks[index],
      for (var index = 0; index < checks.length; index++)
        if (steps[index].state == 'waiting') checks[index],
    ];
    int along({required bool isHigh}) => timings.secondsAlong(begunFirst, {
      for (var index = 0; index < checks.length; index++)
        checks[index].label:
            (steps[index].left!.at(isHigh: isHigh) * 10).round() / 10,
    }, packagesAtOnce: packagesAtOnce).round();
    return {
      'steps': [for (final step in steps) step.json],
      'left': steps.every((step) => step.left != null)
          ? {'low': along(isHigh: false), 'high': along(isHigh: true)}
          : null,
    };
  }
}
