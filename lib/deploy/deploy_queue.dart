import 'deploy_job.dart';

import 'package:collection/collection.dart';
import 'package:ethan_utils/headless.dart';

import '../version_skew/known_names.dart';

/// Waiting jobs plus whether restart after queue is armed.
class const DeployQueue({
  final List<DeployJob> waiting = const [],
  final List<DeployJob>? active,
  final bool restartAfterQueue = false,
}) {
  factory fromJson(Map<String, dynamic> json) {
    final jobMaps = json['jobs'] as List<dynamic>? ?? const [];
    return DeployQueue(
      waiting: jobMaps.readEach(DeployJob.fromJson),
      active: (json['active'] as List<dynamic>?)?.readEach(DeployJob.fromJson),
      restartAfterQueue: json['restartAfterQueue'] as bool? ?? false,
    );
  }

  /// The project of the deploy that is running or next to run, or null when none
  /// will. A deploy held for another session's changes is left out: it may wait
  /// for hours.
  String? get deployingProjectName => [
    ...?active,
    ...waiting,
  ].firstWhereOrNull((job) => !job.isHeld)?.projectName;

  Map<String, dynamic> toJson() => {
    'jobs': waiting.map((job) => job.toJson()).toList(),
    if (active case final jobs?) 'active': jobs.mapL((job) => job.toJson()),
    'restartAfterQueue': restartAfterQueue,
  };
}
