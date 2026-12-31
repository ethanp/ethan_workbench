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

  /// Deploys it could not queue, such as `books ios (reason)`.
  final List<String> notQueued = const [],

  /// Deploys that have to wait for an open workout, such as `workouts ios`.
  final List<String> afterAnyWorkout = const [],
}) {
  /// This with what [earlier] trains left to do as well.
  TrainOutcome including(List<TrainOutcome> earlier) {
    List<String> all(List<String> Function(TrainOutcome outcome) of) => {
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

  Map<String, Object?> toJson() => {
    'isShipped': isLanded,
    'message': message,
    'cause': ?cause,
    'files': files,
    'jobIds': jobIds,
    'notQueued': notQueued,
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
      notQueued: list('notQueued'),
      afterAnyWorkout: list('afterAnyWorkout'),
    );
  }
}
