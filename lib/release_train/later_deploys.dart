import 'package:path/path.dart' as path;

import 'json_lines.dart';
import 'recorded_train.dart';

/// A deploy the factory queued for what a train landed, after that train had
/// recorded the ones it queued itself.
class const LaterDeploy({
  required final String jobId,
  required final DateTime queuedAt,

  /// The items it was queued for.
  required final List<String> itemIds,

  /// Whether it was kept back until no workout was open.
  required final bool isAfterWorkout,
}) {
  factory fromJson(Map<String, dynamic> json) => LaterDeploy(
    jobId: json['job'] as String,
    queuedAt: DateTime.parse(json['at'] as String),
    itemIds: (json['items'] as List<dynamic>).cast<String>(),
    isAfterWorkout: json['isAfterWorkout'] as bool,
  );

  Map<String, Object?> toJson() => {
    'at': queuedAt.toUtc().toIso8601String(),
    'job': jobId,
    'items': itemIds,
    'isAfterWorkout': isAfterWorkout,
  };

  bool _isOfItemAboard(RecordedTrain train) => itemIds.any(
    (id) => train.itemIdStarts.any((idStart) => id.startsWith(idStart)),
  );
}

/// The [LaterDeploy]s, in `later_deploys.jsonl`.
class LaterDeploys(
  /// `.release_train`.
  final String trainFolder,
) {
  late final JsonLines _file = JsonLines(
    path.join(trainFolder, 'later_deploys.jsonl'),
  );

  void note(LaterDeploy deploy) => _file.append([deploy.toJson()]);

  /// By when its train started. Each belongs to the last of [trains], oldest
  /// first, that carried one of its items before it was queued.
  Map<DateTime, List<LaterDeploy>> byTrainStart(List<RecordedTrain> trains) {
    final Map<DateTime, List<LaterDeploy>> byTrainStart = {};
    for (final record in _file.read()) {
      final deploy = LaterDeploy.fromJson(record);
      final RecordedTrain? itsTrain = trains
          .where(
            (train) =>
                train.startedAt.isBefore(deploy.queuedAt) &&
                deploy._isOfItemAboard(train),
          )
          .lastOrNull;
      if (itsTrain == null) continue;
      (byTrainStart[itsTrain.startedAt] ??= []).add(deploy);
    }
    return byTrainStart;
  }
}
