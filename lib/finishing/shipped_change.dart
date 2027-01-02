import '../deploy/deploy_platform.dart';
import '../version_skew/known_names.dart';

/// A change a session committed and handed to the factory, as the feedback
/// service serves it.
class const ShippedChange({
  required final String feedbackId,

  /// Which ship of it this is: the service refuses what quotes an earlier one.
  /// Null for one shipped before ships had ids.
  final String? shipmentId,

  /// Project ids to install even if only a shared package changed under them.
  required final List<String> apps,
  required final String resolution,
  required final String changeSummary,

  /// Set once a train has taken it.
  final TrainOutcome? landed,
}) {
  /// Null unless [json], one piece of served feedback, is the factory's to finish.
  static ShippedChange? fromFeedback(Map<String, dynamic> json) {
    final shipment = json['shipment'] as Map<String, dynamic>?;
    if (shipment == null) return null;
    return ShippedChange(
      feedbackId: json['id'] as String,
      shipmentId: shipment['id'] as String?,
      apps: (shipment['apps'] as List<dynamic>).cast<String>(),
      resolution: shipment['resolution'] as String,
      changeSummary: shipment['changeSummary'] as String,
      landed: switch (shipment['landed']) {
        final Map<String, dynamic> landed => TrainOutcome.fromJson(landed),
        _ => null,
      },
    );
  }
}

/// What the release train says became of a change.
class const TrainOutcome({
  required final bool isLanded,
  required final String message,

  /// Why it did not land, in a few words; null once landed.
  final String? cause,

  /// What landed, by path under `Active/`.
  final List<String> files = const [],

  /// The deploys it queued.
  final List<String> jobIds = const [],

  /// Deploys it could not queue, which the factory has yet to.
  final List<UnqueuedDeploy> notQueued = const [],

  /// Deploys that have to wait for an open workout, such as `workouts ios`.
  final List<String> afterAnyWorkout = const [],
}) {
  /// This with what [earlier] trains left to do as well.
  TrainOutcome including(List<TrainOutcome> earlier) {
    List<T> all<T>(List<T> Function(TrainOutcome outcome) of) => {
      for (final outcome in [...earlier, this]) ...of(outcome),
    }.toList();
    return TrainOutcome(
      isLanded: isLanded,
      message: message,
      files: all((outcome) => outcome.files),
      jobIds: all((outcome) => outcome.jobIds),
      notQueued: all((outcome) => outcome.notQueued),
      afterAnyWorkout: all((outcome) => outcome.afterAnyWorkout),
    );
  }

  /// Whether finishing it starts a deploy, which a held factory refuses.
  bool get hasDeploysToQueue =>
      notQueued.isNotEmpty || afterAnyWorkout.isNotEmpty;

  /// This outcome once more of its deploys are in the queue.
  TrainOutcome withQueued({
    required List<String> jobIds,
    required List<UnqueuedDeploy> notQueued,
  }) => TrainOutcome(
    isLanded: isLanded,
    message: message,
    cause: cause,
    files: files,
    jobIds: jobIds,
    notQueued: notQueued,
    afterAnyWorkout: afterAnyWorkout,
  );

  Map<String, Object?> toJson() => {
    'isShipped': isLanded,
    'message': message,
    'cause': ?cause,
    'files': files,
    'jobIds': jobIds,
    'notQueued': [for (final deploy in notQueued) deploy.toJson()],
    'afterAnyWorkout': afterAnyWorkout,
  };

  factory fromJson(Map<String, dynamic> json) {
    List<String> list(String key) =>
        (json[key] as List<dynamic>? ?? const []).cast<String>();
    return TrainOutcome(
      isLanded: json['isShipped'] as bool,
      message: json['message'] as String,
      cause: json['cause'] as String?,
      files: list('files'),
      jobIds: list('jobIds'),
      // Not read with readEach: a deploy left out would never be queued.
      notQueued: [
        for (final deploy in json['notQueued'] as List<dynamic>? ?? const [])
          UnqueuedDeploy.fromJson(deploy as Map<String, dynamic>),
      ],
      afterAnyWorkout: list('afterAnyWorkout'),
    );
  }
}

/// A landed app still to be put in the deploy queue for one platform.
class const UnqueuedDeploy({
  required final String appId,
  required final DeployPlatform platform,
}) {
  factory fromJson(Map<String, dynamic> json) => UnqueuedDeploy(
    appId: json['appId'] as String,
    platform: DeployPlatform.values.named(json['platform']),
  );

  Map<String, Object?> toJson() => {'appId': appId, 'platform': platform.name};

  @override
  bool operator ==(Object other) =>
      other is UnqueuedDeploy &&
      other.appId == appId &&
      other.platform == platform;

  @override
  int get hashCode => Object.hash(appId, platform);
}
