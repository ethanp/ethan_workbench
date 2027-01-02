/// What the Dashboard shows, as the daemon decides it. Free of Flutter: the
/// daemon builds it, and the phone may read a copy of it from the home server.
library;

import '../claude_limits/claude_plan_limits.dart';
import '../version_skew/known_names.dart';

/// What is watched, in the order the Dashboard links to it.
enum DashboardGrain({required final String title}) {
  factory(title: 'Factory'),
  apps(title: 'Apps'),
  agents(title: 'Agents'),
  mac(title: 'Mac'),
  tasks(title: 'Tasks'),
}

/// What raises an alert, in the order the Dashboard lists them. Red kinds are
/// counted on the tab.
enum AlertKind({required final String label, final bool isRed = false}) {
  needsYou(label: 'Needs you', isRed: true),
  failed(label: 'Failed', isRed: true),
  stuck(label: 'Stuck'),
  overLimit(label: 'Over limit'),
  blind(label: 'Blind'),

  /// A kind another version raised and this one does not know. Whether it is red
  /// is the alert's to say: see [DashboardAlert.isRed].
  unknown(label: 'Alert'),
}

/// Where an alert's evidence is.
enum AlertEvidence() {
  feedback,
  deploys,
  backups,
  grain,

  /// Somewhere this version does not know of, so there is no way to it.
  unknown,
}

class const DashboardAlert({
  /// Names the condition, so that one cause is one alert.
  required final String cause,
  required final AlertKind kind,
  required final String title,
  required final String detail,

  /// Null when this version does not know it.
  required final DashboardGrain? grain,
  final DateTime? since,
  final AlertEvidence evidence = AlertEvidence.grain,

  /// The item to open, for [AlertEvidence.feedback].
  final String? feedbackId,

  /// Tells apart two happenings of one cause that can follow each other with
  /// the cause never seen to end, such as two failed deploys. Empty when the
  /// cause ending is what separates them.
  final String occurrence = '',

  /// What the version that raised it calls a [kind] that is unknown here, kept
  /// so that passing the alert on loses nothing.
  final String? unknownKindName,
  final bool? _isRedByItsWriter,
}) {
  /// Whether it is counted on the tab and pushed. One whose kind is unknown is,
  /// unless whoever raised it says that it is not.
  bool get isRed =>
      kind == AlertKind.unknown ? _isRedByItsWriter ?? true : kind.isRed;

  /// The alert that says pushing to the phone fails, which is not itself pushed.
  static const phonePushCause = 'phone-push';

  factory fromJson(Map<String, dynamic> json) {
    final AlertKind kind = AlertKind.values.namedOr(json['kind'], .unknown);
    return DashboardAlert(
      cause: json['cause'] as String,
      kind: kind,
      unknownKindName: kind == AlertKind.unknown
          ? json['kind'] as String
          : null,
      isRedByItsWriter: json['isRed'] as bool?,
      title: json['title'] as String,
      detail: json['detail'] as String,
      grain: DashboardGrain.values.namedOrNull(json['grain']),
      since: DateTime.tryParse(json['since'] as String? ?? '')?.toLocal(),
      evidence: AlertEvidence.values.namedOr(json['evidence'], .unknown),
      feedbackId: json['feedbackId'] as String?,
      occurrence: json['occurrence'] as String? ?? '',
    );
  }

  Map<String, Object?> toJson() => {
    'cause': cause,
    'kind': unknownKindName ?? kind.name,
    'isRed': isRed,
    'title': title,
    'detail': detail,
    'grain': grain?.name,
    'since': since?.toUtc().toIso8601String(),
    'evidence': evidence.name,
    'feedbackId': feedbackId,
    'occurrence': occurrence,
  };
}

/// An alert the user has put away, on every device, as it stood then.
class const AlertDismissal({
  required final DashboardAlert alert,
  required final DateTime dismissedAt,
}) {
  /// Whether [raised] is the very happening that was dismissed.
  bool hides(DashboardAlert raised) =>
      raised.cause == alert.cause && raised.occurrence == alert.occurrence;

  factory fromJson(Map<String, dynamic> json) => AlertDismissal(
    alert: DashboardAlert.fromJson(json['alert'] as Map<String, dynamic>),
    dismissedAt: DateTime.parse(json['dismissedAt'] as String).toLocal(),
  );

  Map<String, Object?> toJson() => {
    'alert': alert.toJson(),
    'dismissedAt': dismissedAt.toUtc().toIso8601String(),
  };
}

/// How the readings in one hour or day make its figure.
enum MeasureAggregation() {
  mean,
  median,
  sum,
  highest,
  lowest,
}

/// One thing with a daily figure. Lower is better for all but [freeDisk].
enum DashboardMeasure({
  required final DashboardGrain grain,
  required final String title,
  required final String unit,
  required final MeasureAggregation aggregation,
  final int decimals = 0,

  /// Measured per app, or per [InstallTimePart], and never as one figure.
  final bool isByPart = false,
}) {
  appStartup(
    grain: DashboardGrain.apps,
    title: 'Startup',
    unit: 's',
    aggregation: MeasureAggregation.median,
    decimals: 2,
    isByPart: true,
  ),
  appMemory(
    grain: DashboardGrain.apps,
    title: 'Memory',
    unit: 'MB',
    aggregation: MeasureAggregation.mean,
    isByPart: true,
  ),
  appProcessor(
    grain: DashboardGrain.apps,
    title: 'Processor',
    unit: '%',
    aggregation: MeasureAggregation.mean,
    decimals: 1,
    isByPart: true,
  ),
  appSize(
    grain: DashboardGrain.apps,
    title: 'Size on disk',
    unit: 'MB',
    aggregation: MeasureAggregation.highest,
    isByPart: true,
  ),

  /// Those of each session on feedback, on the day it began, by the app.
  tokensUsed(
    grain: DashboardGrain.agents,
    title: 'Tokens a day',
    unit: 'M',
    aggregation: MeasureAggregation.sum,
    decimals: 1,
    isByPart: true,
  ),
  tokensPerItem(
    grain: DashboardGrain.agents,
    title: 'Tokens per shipped item',
    unit: 'M',
    aggregation: MeasureAggregation.median,
    decimals: 1,
  ),
  messageToInstalled(
    grain: DashboardGrain.factory,
    title: 'Message to installed',
    unit: 'min',
    aggregation: MeasureAggregation.median,
  ),

  /// [messageToInstalled] split by [InstallTimePart]. A mean, whose parts add
  /// up; the median of each part would not.
  installTimePart(
    grain: DashboardGrain.factory,
    title: 'Where the minutes go',
    unit: 'min',
    aggregation: MeasureAggregation.mean,
    isByPart: true,
  ),
  testTime(
    grain: DashboardGrain.factory,
    title: 'Test time a day',
    unit: 'h',
    aggregation: MeasureAggregation.sum,
    decimals: 1,
    isByPart: true,
  ),
  testQueueWait(
    grain: DashboardGrain.factory,
    title: 'Wait for a test slot',
    unit: 's',
    aggregation: MeasureAggregation.median,
  ),
  trainTime(
    grain: DashboardGrain.factory,
    title: 'Release train',
    unit: 'min',
    aggregation: MeasureAggregation.median,
    decimals: 1,
  ),
  deployFailures(
    grain: DashboardGrain.factory,
    title: 'Deploy failures a day',
    unit: '',
    aggregation: MeasureAggregation.sum,
  ),
  deploysWorked(
    grain: DashboardGrain.factory,
    title: 'Deploys that worked a day',
    unit: '',
    aggregation: MeasureAggregation.sum,
  ),
  processor(
    grain: DashboardGrain.mac,
    title: 'Processor',
    unit: '%',
    aggregation: MeasureAggregation.mean,
  ),
  memoryUsed(
    grain: DashboardGrain.mac,
    title: 'Memory used',
    unit: 'GB',
    aggregation: MeasureAggregation.mean,
    decimals: 1,
  ),
  swap(
    grain: DashboardGrain.mac,
    title: 'Swap',
    unit: 'GB',
    aggregation: MeasureAggregation.highest,
    decimals: 1,
  ),
  freeDisk(
    grain: DashboardGrain.mac,
    title: 'Disk free',
    unit: 'GB',
    aggregation: MeasureAggregation.lowest,
  );

  /// Such as `1.90 s`, or in the next unit up where the number would be long:
  /// `1.1 GB`, `1 h 35`, `1.2B`.
  String figure(double value) {
    if (unit == 'MB' && value >= 999.5) {
      return '${(value / 1000).toStringAsFixed(1)} GB';
    }
    if (unit == 'min' && value >= 59.5) {
      final int minutes = value.round();
      return minutes % 60 == 0
          ? '${minutes ~/ 60} h'
          : '${minutes ~/ 60} h ${minutes % 60}';
    }
    if (unit == 'M' && value >= 9.95) {
      return value < 999.5
          ? '${value.round()}M'
          : '${(value / 1000).toStringAsFixed(1)}B';
    }
    final String number = value.toStringAsFixed(decimals);
    if (unit.isEmpty) return number;
    return unit == '%' || unit == 'M' ? '$number$unit' : '$number $unit';
  }
}

/// A figure over one hour or day, which [start] begins.
class const MeasurePoint(final DateTime start, final double value);

/// One record behind a figure.
class const MeasureEvidence({
  required final DateTime at,
  required final String label,
  required final double value,
  final String? feedbackId,
});

/// Where the time from a message to its install goes, in order.
enum InstallTimePart() {
  /// For a session to begin, or for the user to answer a review.
  waiting,
  building,

  /// Its session's test runs, waits for a test slot included.
  testing,

  /// From its session letting go of it to installed.
  shipping;

  String get title => name[0].toUpperCase() + name.substring(1);
}

/// A [DashboardMeasure] over time, for one part where it [DashboardMeasure.isByPart].
class const MeasureSeries({
  required final DashboardMeasure measure,
  required final List<MeasurePoint> hours,
  required final List<MeasurePoint> days,

  /// The app, or the name of the [InstallTimePart]; null for a measure that is
  /// one figure.
  final String? subject,
  final double? limit,

  /// Newest first.
  final List<MeasureEvidence> evidence = const [],
}) {
  double? get latest => days.lastOrNull?.value;

  bool get isOverLimit => limit != null && latest != null && latest! > limit!;

  factory fromJson(Map<String, dynamic> json) {
    List<MeasurePoint> points(String key) => [
      for (final point in json[key] as List<dynamic>)
        MeasurePoint(
          DateTime.parse((point as List<dynamic>)[0] as String).toLocal(),
          (point[1] as num).toDouble(),
        ),
    ];
    return MeasureSeries(
      measure: DashboardMeasure.values.named(json['measure']),
      subject: json['subject'] as String?,
      limit: (json['limit'] as num?)?.toDouble(),
      hours: points('hours'),
      days: points('days'),
      evidence: [
        for (final record in json['evidence'] as List<dynamic>)
          MeasureEvidence(
            at: DateTime.parse((record as Map<String, dynamic>)['at'] as String)
                .toLocal(),
            label: record['label'] as String,
            value: (record['value'] as num).toDouble(),
            feedbackId: record['feedbackId'] as String?,
          ),
      ],
    );
  }

  Map<String, Object?> toJson() {
    List<Object> points(List<MeasurePoint> points) => [
      for (final point in points)
        [point.start.toUtc().toIso8601String(), point.value],
    ];
    return {
      'measure': measure.name,
      'subject': subject,
      'limit': limit,
      'hours': points(hours),
      'days': points(days),
      'evidence': [
        for (final record in evidence)
          {
            'at': record.at.toUtc().toIso8601String(),
            'label': record.label,
            'value': record.value,
            'feedbackId': record.feedbackId,
          },
      ],
    };
  }
}

/// One session, as the Agents grain lists it.
class const DashboardSession({
  required final String name,

  /// `working`, `waiting` or `stuck`.
  required final String state,
  required final String detail,
  final String? feedbackId,
}) {
  factory fromJson(Map<String, dynamic> json) => DashboardSession(
    name: json['name'] as String,
    state: json['state'] as String,
    detail: json['detail'] as String,
    feedbackId: json['feedbackId'] as String?,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'state': state,
    'detail': detail,
    'feedbackId': feedbackId,
  };
}

/// Whether the factory has room for another session, and what that rests on.
class const DashboardRoom({
  required final int busyBays,
  required final int bayLimit,

  /// The one thing holding new work, as it reads after **No room:**; null while
  /// there is room.
  final String? holdup,

  /// Null when not read lately.
  final ClaudePlanLimits? claude,
  final double? freeDiskGB,

  /// The whole of the disk [freeDiskGB] is free on.
  final double? diskSizeGB,
}) {
  factory fromJson(Map<String, dynamic> json) => DashboardRoom(
    busyBays: json['busyBays'] as int,
    bayLimit: json['bayLimit'] as int,
    holdup: json['holdup'] as String?,
    claude: json['claude'] == null
        ? null
        : ClaudePlanLimits.fromJson(json['claude'] as Map<String, dynamic>),
    freeDiskGB: (json['freeDiskGB'] as num?)?.toDouble(),
    diskSizeGB: (json['diskSizeGB'] as num?)?.toDouble(),
  );

  Map<String, Object?> toJson() => {
    'busyBays': busyBays,
    'bayLimit': bayLimit,
    'holdup': holdup,
    'claude': claude?.toJson(),
    'freeDiskGB': freeDiskGB,
    'diskSizeGB': diskSizeGB,
  };
}

/// Something that got better: a failed deploy that then succeeded, or a piece
/// of feedback that shipped.
class const DashboardChange({
  required final String title,

  /// When it was installed or resolved.
  required final DateTime at,

  /// For a repaired deploy, when it failed and why; null for shipped feedback.
  final DateTime? failedAt,
  final String? failure,

  /// The shipped feedback; null for a repaired deploy.
  final String? feedbackId,

  /// Whether the change has nothing on screen to see.
  final bool isUnderTheHood = false,
}) {
  bool get isRepair => failedAt != null;

  /// Whether this is news to one who last looked at [mark]. A repair is only
  /// when the failure itself came after.
  bool isSince(DateTime mark) => (failedAt ?? at).isAfter(mark);

  factory fromJson(Map<String, dynamic> json) => DashboardChange(
    title: json['title'] as String,
    at: DateTime.parse(json['at'] as String).toLocal(),
    failedAt: DateTime.tryParse(json['failedAt'] as String? ?? '')?.toLocal(),
    failure: json['failure'] as String?,
    feedbackId: json['feedbackId'] as String?,
    isUnderTheHood: json['isUnderTheHood'] as bool? ?? false,
  );

  Map<String, Object?> toJson() => {
    'title': title,
    'at': at.toUtc().toIso8601String(),
    'failedAt': failedAt?.toUtc().toIso8601String(),
    'failure': failure,
    'feedbackId': feedbackId,
    'isUnderTheHood': isUnderTheHood,
  };
}

class const DashboardReport({
  required final DateTime readAt,

  /// Red first, then newest.
  required final List<DashboardAlert> alerts,
  required final List<MeasureSeries> series,
  required final List<DashboardSession> sessions,

  /// Null when the feedback that holds the bays could not be read.
  final DashboardRoom? room,

  /// What got better lately, newest first.
  final List<DashboardChange> changes = const [],

  /// How the causes begin whose records could not be read, so that their
  /// missing from [alerts] does not mean they ended.
  final List<String> unreadCauseStarts = const [],
}) {
  List<MeasureSeries> seriesOf(DashboardGrain grain) => [
    for (final each in series)
      if (each.measure.grain == grain) each,
  ];

  /// One series, or one a part where [measure] is measured by part.
  Iterable<MeasureSeries> seriesFor(DashboardMeasure measure) =>
      series.where((each) => each.measure == measure);

  int sessionCount(String state) =>
      sessions.where((session) => session.state == state).length;

  factory fromJson(Map<String, dynamic> json) => DashboardReport(
    readAt: DateTime.parse(json['readAt'] as String).toLocal(),
    alerts: (json['alerts'] as List<dynamic>).readEach(DashboardAlert.fromJson),
    series: (json['series'] as List<dynamic>).readEach(MeasureSeries.fromJson),
    sessions: [
      for (final session in json['sessions'] as List<dynamic>)
        DashboardSession.fromJson(session as Map<String, dynamic>),
    ],
    room: json['room'] == null
        ? null
        : DashboardRoom.fromJson(json['room'] as Map<String, dynamic>),
    changes: [
      for (final change in json['changes'] as List<dynamic>? ?? const [])
        DashboardChange.fromJson(change as Map<String, dynamic>),
    ],
    unreadCauseStarts: [
      ...(json['unreadCauseStarts'] as List<dynamic>? ?? const [])
          .cast<String>(),
    ],
  );

  Map<String, Object?> toJson() => {
    'readAt': readAt.toUtc().toIso8601String(),
    'alerts': [for (final alert in alerts) alert.toJson()],
    'series': [for (final each in series) each.toJson()],
    'sessions': [for (final session in sessions) session.toJson()],
    'room': room?.toJson(),
    'changes': [for (final change in changes) change.toJson()],
    'unreadCauseStarts': unreadCauseStarts,
  };
}
