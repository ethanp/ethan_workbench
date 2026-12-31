import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'train_check.dart';

/// What the copy committed in one repo: after [base] up to [head].
class const RiderCommits({
  required final String base,
  required final String head,
});

/// A copy waiting for a release train to take its commits to main.
class const QueuedRider({
  /// The copy's name.
  required final String name,

  /// Project ids to deploy even if only a shared package changed.
  required final List<String> apps,

  /// By repo.
  required final Map<String, RiderCommits> heads,

  /// What a train would check for this rider, by which its time is estimated.
  final List<TrainCheck>? checks,
  required final String queuedAt,

  /// What holds it, while something does.
  final String? waitingFor,
}) {
  factory fromJson(Map<String, dynamic> json) => QueuedRider(
    name: json['name'] as String,
    apps: (json['apps'] as List<dynamic>? ?? const []).cast<String>(),
    heads: {
      for (final MapEntry(:key, :value)
          in (json['heads'] as Map<String, dynamic>).entries)
        key: RiderCommits(
          base: (value as Map<String, dynamic>)['base'] as String,
          head: value['head'] as String,
        ),
    },
    checks: json['checks'] == null
        ? null
        : [
            for (final check in json['checks'] as List<dynamic>)
              TrainCheck.fromJson(check as Map<String, dynamic>),
          ],
    queuedAt: json['queuedAt'] as String,
    waitingFor: json['waitingFor'] as String?,
  );

  /// One time a rider joined the queue: shipping again makes another.
  String get queuing => '$name $queuedAt';

  Map<String, Object?> toJson() => {
    'name': name,
    'apps': apps,
    'heads': {
      for (final MapEntry(:key, :value) in heads.entries)
        key: {'base': value.base, 'head': value.head},
    },
    'checks': ?checks?.map((check) => check.toJson()).toList(),
    'queuedAt': queuedAt,
    'waitingFor': waitingFor,
  };
}

/// The release train under way. What is queued and not among its [riders] waits
/// for the next one.
class const RunningTrain({
  required final int pid,
  required final String startedAt,
  required final List<String> riders,

  /// Those it set out to run, without the ones a recent pass stands for, each
  /// with the test files it takes.
  final List<TrainCheck>? checks,

  /// Packages it checks side by side. Null from a train started by a build
  /// that did not note it.
  final int? packagesAtOnce,
}) {
  bool carries(QueuedRider rider) => riders.contains(rider.queuing);
}

/// The files the release train keeps in `.feedback_copies/.release_train`.
class const TrainQueue(
  /// `.feedback_copies`.
  final String copiesFolder,
) {
  String get folder => path.join(copiesFolder, '.release_train');
  File _riderFile(String name) =>
      File(path.join(folder, 'queue', '$name.json'));
  File get _runningFile => File(path.join(folder, 'running.json'));

  bool isQueued(String name) => _riderFile(name).existsSync();

  /// A train takes its riders off the queue as it goes, so one may be gone.
  QueuedRider? riderNamed(String name) {
    try {
      return QueuedRider.fromJson(
        jsonDecode(_riderFile(name).readAsStringSync()) as Map<String, dynamic>,
      );
    } on PathNotFoundException {
      return null;
    }
  }

  List<QueuedRider> riders() {
    final queue = Directory(path.join(folder, 'queue'));
    if (!queue.existsSync()) return [];
    return [
      for (final file in queue.listSync())
        if (riderNamed(path.basenameWithoutExtension(file.path))
            case final QueuedRider rider)
          rider,
    ];
  }

  void save(QueuedRider rider) => _riderFile(rider.name)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(rider.toJson()));

  void remove(String name) {
    if (isQueued(name)) _riderFile(name).deleteSync();
  }

  void noteRunning(RunningTrain train) => _runningFile.writeAsStringSync(
    jsonEncode({
      'pid': train.pid,
      'startedAt': train.startedAt,
      'riders': train.riders,
      'checks': train.checks?.map((check) => check.toJson()).toList(),
      'packagesAtOnce': train.packagesAtOnce,
    }),
  );

  void noteOver() {
    if (_runningFile.existsSync()) _runningFile.deleteSync();
  }

  /// The train under way, or null. One that was killed leaves its file behind,
  /// so its process must still be there.
  RunningTrain? running() {
    if (!_runningFile.existsSync()) return null;
    final train =
        jsonDecode(_runningFile.readAsStringSync()) as Map<String, dynamic>;
    final int trainPid = train['pid'] as int;
    final ProcessResult found = Process.runSync('/bin/ps', ['-p', '$trainPid']);
    if (found.exitCode != 0) return null;
    return RunningTrain(
      pid: trainPid,
      startedAt: train['startedAt'] as String,
      riders: (train['riders'] as List<dynamic>).cast<String>(),
      checks: train['checks'] == null
          ? null
          : [
              for (final check in train['checks'] as List<dynamic>)
                TrainCheck.fromJson(check as Map<String, dynamic>),
            ],
      packagesAtOnce: train['packagesAtOnce'] as int?,
    );
  }
}
