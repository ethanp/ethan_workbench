import 'dart:io';

import 'package:path/path.dart' as path;

import '../release_train/json_lines.dart';

/// A step the finisher takes on the home server.
enum ServerStep { migration, serverDeploy, bankPullDeploy }

/// How long the finisher's steps on the home server have taken.
class const ServerStepTimes(
  /// `.feedback_copies/.release_train`.
  final String folder,
) {
  static const _runsSampled = 5;

  String get _file => path.join(folder, 'server_steps.jsonl');

  void note(ServerStep step, Duration took) {
    Directory(folder).createSync(recursive: true);
    JsonLines(_file).append([
      {'step': step.name, 'seconds': took.inSeconds},
    ]);
  }

  /// The median of the last runs of [step]; zero before the first is recorded.
  Duration usual(ServerStep step) {
    final List<int> seconds = [
      for (final run in JsonLines(_file).read())
        if (run['step'] == step.name) run['seconds'] as int,
    ];
    if (seconds.isEmpty) return Duration.zero;
    final List<int> latest = seconds.reversed.take(_runsSampled).toList()
      ..sort();
    return Duration(seconds: latest[latest.length ~/ 2]);
  }
}
