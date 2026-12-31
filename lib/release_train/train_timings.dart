import 'dart:math';

import 'past_run.dart';
import 'train_check.dart';

/// What `timings.jsonl` says about how long trains take. A train's line follows
/// the lines of its steps.
class TrainTimings {
  /// Trains that the usual time of any train is the median of.
  static const _trainsSampled = 20;

  /// Passed runs of a check that its usual time is the average of. Few, and
  /// averaged, since that came closest when replayed on recorded trains: what a
  /// check takes follows how busy the Mac is lately.
  static const _runsSampled = 5;

  /// Steps of a train that are not checks of the code on it.
  static const _stackStep = 'stack';
  static const _landStep = 'land and queue deploys';

  final int packagesAtOnce;

  /// Seconds of each train that ran checks and landed, oldest first.
  final List<double> _landed = [];

  /// By a check's label, its passed runs, oldest first.
  final Map<String, List<PastRun>> _passedRuns = {};

  final List<double> _stackSeconds = [];
  final List<double> _landSeconds = [];

  TrainTimings(
    List<Map<String, dynamic>> records, {
    required this.packagesAtOnce,
  }) {
    var steps = <Map<String, dynamic>>[];
    for (final record in records) {
      final String step = record['step'] as String;
      if (!step.startsWith('train of ')) {
        steps.add(record);
        continue;
      }
      // A killed train leaves steps and no line of its own.
      final List<Map<String, dynamic>> own = [
        for (final each in steps)
          if ((each['at'] as String).compareTo(record['at'] as String) >= 0)
            each,
      ];
      steps = [];
      _noteTrain((record['seconds'] as num).toDouble(), own);
    }
  }

  void _noteTrain(double seconds, List<Map<String, dynamic>> steps) {
    final bool ranChecks = steps.any(
      (each) => each['step'] != _stackStep && each['step'] != _landStep,
    );
    final bool hasLanded = steps.any(
      (each) => each['step'] == _landStep && each['passed'] != false,
    );
    if (ranChecks && hasLanded) _landed.add(seconds);
    for (final each in steps) {
      final String step = each['step'] as String;
      final double stepSeconds = (each['seconds'] as num).toDouble();
      if (step == _stackStep) {
        _stackSeconds.add(stepSeconds);
      } else if (step == _landStep) {
        _landSeconds.add(stepSeconds);
      } else if (each['passed'] == true && !step.contains(': ')) {
        // A rerun of a few files names them after a colon and says nothing of
        // the whole.
        _passedRuns
            .putIfAbsent(step, () => [])
            .add(
              PastRun(
                seconds: stepSeconds,
                load: (each['load'] as num?)?.toDouble(),
              ),
            );
      }
    }
  }

  static double? _median(List<double> seconds) {
    if (seconds.isEmpty) return null;
    final List<double> sorted = [...seconds]..sort();
    return (sorted[(sorted.length - 1) >> 1] + sorted[sorted.length >> 1]) / 2;
  }

  List<double> _latest(List<double> seconds, int count) =>
      seconds.sublist(max(0, seconds.length - count));

  int? get usualSeconds => _median(_latest(_landed, _trainsSampled))?.round();

  List<PastRun> passedRunsOf(String label) => _passedRuns[label] ?? const [];

  /// A whole train running [checks]. Null when the checks are unknown or one is
  /// of a sort never run.
  int? secondsFor(List<TrainCheck>? checks) {
    if (checks == null) return null;
    final Map<String, double> lengths = {};
    for (final check in checks) {
      final double? usual = _usualCheck(check.label);
      if (usual == null) return null;
      lengths[check.label] = usual;
    }
    return ((_median(_stackSeconds) ?? 0) + secondsAlong(checks, lengths))
        .round();
  }

  /// [checks] of the [lengths] given by label, laid out as the train runs them:
  /// each package's one after another, [packagesAtOnce] packages side by side,
  /// then the builds, then landing.
  double secondsAlong(List<TrainCheck> checks, Map<String, double> lengths) {
    final List<double> lanes = List.filled(packagesAtOnce, 0);
    final Map<String, List<TrainCheck>> byPackage = {};
    for (final check in checks) {
      if (!check.kind.isBuild) {
        byPackage.putIfAbsent(check.folder, () => []).add(check);
      }
    }
    for (final ofPackage in byPackage.values) {
      final int free = lanes.indexOf(lanes.reduce(min));
      for (final check in ofPackage) {
        lanes[free] += lengths[check.label]!;
      }
    }
    var builds = 0.0;
    for (final check in checks) {
      if (check.kind.isBuild) builds += lengths[check.label]!;
    }
    return lanes.reduce(max) + builds + (_median(_landSeconds) ?? 0);
  }

  double _average(List<PastRun> runs) =>
      runs.fold(0.0, (total, run) => total + run.seconds) / runs.length;

  List<PastRun> _recent(List<PastRun> runs) =>
      runs.sublist(max(0, runs.length - _runsSampled));

  /// For a check never passed before, such as a new package's: the usual one of
  /// its sort.
  double? _usualCheck(String label) {
    final List<PastRun>? own = _passedRuns[label];
    if (own != null) return _average(_recent(own));
    final String sort = label.substring(0, label.indexOf(' in ') + 4);
    return _median([
      for (final MapEntry(key: other, value: runs) in _passedRuns.entries)
        if (other.startsWith(sort))
          for (final run in _recent(runs)) run.seconds,
    ]);
  }
}
