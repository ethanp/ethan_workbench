/// From [from] until [to].
class const TimelineSpan({
  required final DateTime from,
  required final DateTime to,
}) {
  factory fromJson(Map<String, dynamic> json) => TimelineSpan(
    from: DateTime.parse(json['from'] as String),
    to: DateTime.parse(json['to'] as String),
  );

  Map<String, Object> toJson() => {
    'from': from.toUtc().toIso8601String(),
    'to': to.toUtc().toIso8601String(),
  };

  Duration get length => to.difference(from);

  /// Without what is outside [from] and [to]; null when nothing is left.
  TimelineSpan? within(DateTime from, DateTime to) {
    final TimelineSpan inside = TimelineSpan(
      from: this.from.isBefore(from) ? from : this.from,
      to: this.to.isAfter(to) ? to : this.to,
    );
    return inside.to.isAfter(inside.from) ? inside : null;
  }

  /// The time [spans] cover, those that overlap made one, oldest first.
  static List<TimelineSpan> covered(Iterable<TimelineSpan> spans) {
    final List<TimelineSpan> covered = [];
    for (final span
        in spans.toList()
          ..sort((left, right) => left.from.compareTo(right.from))) {
      if (covered.isEmpty || span.from.isAfter(covered.last.to)) {
        covered.add(span);
      } else if (span.to.isAfter(covered.last.to)) {
        covered.last = TimelineSpan(from: covered.last.from, to: span.to);
      }
    }
    return covered;
  }
}

/// One stretch of a session with a session bay.
class const SessionRun({
  /// Counted from 0.
  required final int bay,

  /// The items it was given.
  required final List<String> itemIds,
  required final DateTime startedAt,

  /// Null while it has the bay.
  required final DateTime? endedAt,

  /// When its own test runs ran, as `scripts/timed_test` measured them.
  required final List<TimelineSpan> testRuns,
}) {
  factory fromJson(Map<String, dynamic> json) => SessionRun(
    bay: json['bay'] as int,
    itemIds: (json['itemIds'] as List<dynamic>).cast<String>(),
    startedAt: DateTime.parse(json['startedAt'] as String),
    endedAt: DateTime.tryParse(json['endedAt'] as String? ?? ''),
    testRuns: [
      for (final span in json['testRuns'] as List<dynamic>)
        TimelineSpan.fromJson(span as Map<String, dynamic>),
    ],
  );

  Map<String, Object?> toJson() => {
    'bay': bay,
    'itemIds': itemIds,
    'startedAt': startedAt.toUtc().toIso8601String(),
    'endedAt': endedAt?.toUtc().toIso8601String(),
    'testRuns': [for (final span in testRuns) span.toJson()],
  };
}

/// One release train, as it recorded itself.
class const TrainRun({
  required final DateTime startedAt,

  /// Null while it runs.
  required final DateTime? endedAt,

  /// The starts of the ids of the items it carried; empty for a train that ran
  /// before this was recorded.
  required final List<String> itemIdStarts,

  /// The deploy jobs queued for what it landed. Empty while it runs, and for a
  /// train that ran before this was recorded.
  required final List<String> deployJobIds,

  /// Those of [deployJobIds] kept back until no workout was open.
  final List<String> jobIdsAfterWorkout = const [],

  /// When its finished test steps ran. Those side by side are one.
  required final List<TimelineSpan> testRuns,
}) {
  factory fromJson(Map<String, dynamic> json) => TrainRun(
    startedAt: DateTime.parse(json['startedAt'] as String),
    endedAt: DateTime.tryParse(json['endedAt'] as String? ?? ''),
    itemIdStarts: (json['itemIdStarts'] as List<dynamic>).cast<String>(),
    // A daemon that predates the record sends none.
    deployJobIds: (json['deployJobIds'] as List<dynamic>? ?? const [])
        .cast<String>(),
    jobIdsAfterWorkout:
        (json['jobIdsAfterWorkout'] as List<dynamic>? ?? const [])
            .cast<String>(),
    testRuns: [
      for (final span in json['testRuns'] as List<dynamic>)
        TimelineSpan.fromJson(span as Map<String, dynamic>),
    ],
  );

  Map<String, Object?> toJson() => {
    'startedAt': startedAt.toUtc().toIso8601String(),
    'endedAt': endedAt?.toUtc().toIso8601String(),
    'itemIdStarts': itemIdStarts,
    'deployJobIds': deployJobIds,
    'jobIdsAfterWorkout': jobIdsAfterWorkout,
    'testRuns': [for (final span in testRuns) span.toJson()],
  };
}

/// What the session bays and the release train did lately, as the daemon reads
/// it from the feedback service and the records on the Mac.
class const FactoryTimelineRecord({
  /// Oldest first.
  required final List<SessionRun> sessions,

  /// Oldest first.
  required final List<TrainRun> trains,
}) {
  static const empty = FactoryTimelineRecord(sessions: [], trains: []);

  factory fromJson(Map<String, dynamic> json) => FactoryTimelineRecord(
    sessions: [
      for (final session in json['sessions'] as List<dynamic>)
        SessionRun.fromJson(session as Map<String, dynamic>),
    ],
    trains: [
      for (final train in json['trains'] as List<dynamic>)
        TrainRun.fromJson(train as Map<String, dynamic>),
    ],
  );

  Map<String, Object> toJson() => {
    'sessions': [for (final session in sessions) session.toJson()],
    'trains': [for (final train in trains) train.toJson()],
  };
}
