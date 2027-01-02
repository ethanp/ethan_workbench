import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_run_record.dart';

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

/// One deploy of an app to a device, with no more than a chart of many needs.
class const InstallRun({
  required final String jobId,
  required final String projectId,
  required final DeployPlatform platform,
  required final DeployJobStatus status,
  required final DateTime startedAt,

  /// Null while it runs.
  required final DateTime? endedAt,
  required final DateTime? requestedAt,
  required final String? requestedBy,
}) {
  /// One whose end was never recorded, since the daemon went down with it, is
  /// taken to have ended as it began.
  factory fromDeployRun(DeployRunRecord run, {required bool isOngoing}) =>
      InstallRun(
        jobId: run.runId,
        projectId: run.projectId,
        platform: run.platform,
        status: run.status,
        startedAt: run.startedAt,
        endedAt: run.finishedAt ?? (isOngoing ? null : run.startedAt),
        requestedAt: run.requestedAt,
        requestedBy: run.requestedBy,
      );

  factory fromJson(Map<String, dynamic> json) => InstallRun(
    jobId: json['jobId'] as String,
    projectId: json['projectId'] as String,
    platform: DeployPlatform.fromName(json['platform'] as String),
    status: DeployJobStatus.fromName(json['status'] as String),
    startedAt: DateTime.parse(json['startedAt'] as String),
    endedAt: DateTime.tryParse(json['endedAt'] as String? ?? ''),
    requestedAt: DateTime.tryParse(json['requestedAt'] as String? ?? ''),
    requestedBy: json['requestedBy'] as String?,
  );

  Map<String, Object?> toJson() => {
    'jobId': jobId,
    'projectId': projectId,
    'platform': platform.name,
    'status': status.name,
    'startedAt': startedAt.toUtc().toIso8601String(),
    'endedAt': endedAt?.toUtc().toIso8601String(),
    'requestedAt': requestedAt?.toUtc().toIso8601String(),
    'requestedBy': requestedBy,
  };
}

/// What the session bays and the release train did since some time, and what was
/// installed, as the daemon reads it from the feedback service and the records
/// on the Mac.
class const FactoryTimelineRecord({
  /// Oldest first.
  required final List<SessionRun> sessions,

  /// Oldest first.
  required final List<TrainRun> trains,

  /// Oldest first, whether a train queued them or not.
  final List<InstallRun> installs = const [],

  /// When the oldest train or install on record began, however far back was
  /// asked for. Null without any.
  final DateTime? earliest,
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
    installs: [
      // A daemon that predates the record sends none.
      for (final install in json['installs'] as List<dynamic>? ?? const [])
        InstallRun.fromJson(install as Map<String, dynamic>),
    ],
    earliest: DateTime.tryParse(json['earliest'] as String? ?? ''),
  );

  Map<String, Object> toJson() => {
    'sessions': [for (final session in sessions) session.toJson()],
    'trains': [for (final train in trains) train.toJson()],
    'installs': [for (final install in installs) install.toJson()],
    'earliest': ?earliest?.toUtc().toIso8601String(),
  };
}
