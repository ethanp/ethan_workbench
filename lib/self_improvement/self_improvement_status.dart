/// What the Dashboard shows of the self-improvement passes. The home server
/// reads it too, as part of the Dashboard's snapshot.
library;

enum ImprovementArea({required final String title}) {
  performance(title: 'Performance'),
  domainDesign(title: 'Domain design'),
  testValue(title: 'Test value'),
  uiCleanliness(title: 'UI cleanliness');
}

/// Claude's own plan limits, as `claude -p /usage` prints them.
class const ClaudePlanLimits({
  /// Of the 5-hour limit, in percent.
  required final double sessionUsed,

  /// Of the week's limit over all models, in percent.
  required final double weeklyUsed,
  required final DateTime weeklyResetsAt,
  required final DateTime readAt,
}) {
  static const _week = Duration(days: 7);

  /// The 5-hour limit must be under this for a pass to start.
  static const _sessionRoom = 50;

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static final _sessionLine = RegExp(r'Current session: ([\d.]+)% used');

  /// `Current week (all models): 2% used · resets Jan 8 at 10am (...)`. The day
  /// is left out when it is today.
  static final _weekLine = RegExp(
    r'Current week \(all models\): ([\d.]+)% used · resets '
    r'(?:([A-Z][a-z]{2}) (\d+) at )?(\d+)(?::(\d\d))?(am|pm)',
  );

  /// Null when [usage] does not state both limits and when the week resets.
  /// The reset is read in this Mac's time zone, which is the one it is printed
  /// in.
  static ClaudePlanLimits? parse(String usage, {required DateTime now}) {
    final RegExpMatch? session = _sessionLine.firstMatch(usage);
    final RegExpMatch? week = _weekLine.firstMatch(usage);
    if (session == null || week == null) return null;
    final int hour =
        int.parse(week.group(4)!) % 12 + (week.group(6) == 'pm' ? 12 : 0);
    final int minute = int.parse(week.group(5) ?? '0');
    final String? monthName = week.group(2);
    DateTime resetsAt;
    if (monthName == null) {
      resetsAt = DateTime(now.year, now.month, now.day, hour, minute);
      if (resetsAt.isBefore(now)) {
        resetsAt = DateTime(now.year, now.month, now.day + 1, hour, minute);
      }
    } else {
      final int month = _months.indexOf(monthName) + 1;
      if (month == 0) return null;
      final int day = int.parse(week.group(3)!);
      resetsAt = DateTime(now.year, month, day, hour, minute);
      // A week that ends in January, read in December.
      if (resetsAt.isBefore(now.subtract(_week))) {
        resetsAt = DateTime(now.year + 1, month, day, hour, minute);
      }
    }
    return ClaudePlanLimits(
      sessionUsed: double.parse(session.group(1)!),
      weeklyUsed: double.parse(week.group(1)!),
      weeklyResetsAt: resetsAt,
      readAt: now,
    );
  }

  /// How much of the limit's week is gone by at [now], in percent.
  double weekGone(DateTime now) =>
      (100 -
              weeklyResetsAt.difference(now).inMinutes *
                  100 /
                  _week.inMinutes)
          .clamp(0, 100)
          .toDouble();

  /// Why these limits leave no room for a pass at [now]; null when they do.
  String? reasonToWait(DateTime now) {
    if (weeklyUsed >= weekGone(now)) {
      return "Claude's weekly use (${weeklyUsed.round()}%) is not below the "
          'share of the week gone by (${weekGone(now).round()}%).';
    }
    if (sessionUsed >= _sessionRoom) {
      return "Claude's 5-hour limit is ${sessionUsed.round()}% used, not under "
          '$_sessionRoom%.';
    }
    return null;
  }

  factory fromJson(Map<String, dynamic> json) => ClaudePlanLimits(
    sessionUsed: (json['sessionUsed'] as num).toDouble(),
    weeklyUsed: (json['weeklyUsed'] as num).toDouble(),
    weeklyResetsAt: DateTime.parse(json['weeklyResetsAt'] as String).toLocal(),
    readAt: DateTime.parse(json['readAt'] as String).toLocal(),
  );

  Map<String, Object?> toJson() => {
    'sessionUsed': sessionUsed,
    'weeklyUsed': weeklyUsed,
    'weeklyResetsAt': weeklyResetsAt.toUtc().toIso8601String(),
    'readAt': readAt.toUtc().toIso8601String(),
  };
}

/// One pass: the feedback item the factory filed, and what came of it.
class const ImprovementPass({
  required final String feedbackId,
  required final ImprovementArea area,

  /// The app's folder under `Flutter/`; null for the factory.
  required final String? app,

  /// What was measured, such as `test time`, and its [unit].
  required final String measure,
  required final String unit,
  required final double before,

  /// The figure as read since it resolved; null until it can be.
  final double? after,
  required final DateTime filedAt,
  final DateTime? resolvedAt,

  /// Whether it changed anything that was installed.
  final bool hasShipped = false,

  /// What changed, in the session's one sentence.
  final String? changeSummary,
  final int? tokens,
}) {
  bool get isUnderWay => resolvedAt == null;

  String get subject => app ?? 'factory';

  ImprovementPass withOutcome({
    required DateTime resolvedAt,
    required bool hasShipped,
    required String? changeSummary,
    required int? tokens,
    required double? after,
  }) => ImprovementPass(
    feedbackId: feedbackId,
    area: area,
    app: app,
    measure: measure,
    unit: unit,
    before: before,
    after: after,
    filedAt: filedAt,
    resolvedAt: resolvedAt,
    hasShipped: hasShipped,
    changeSummary: changeSummary,
    tokens: tokens,
  );

  factory fromJson(Map<String, dynamic> json) => ImprovementPass(
    feedbackId: json['feedbackId'] as String,
    area: ImprovementArea.values.byName(json['area'] as String),
    app: json['app'] as String?,
    measure: json['measure'] as String,
    unit: json['unit'] as String,
    before: (json['before'] as num).toDouble(),
    after: (json['after'] as num?)?.toDouble(),
    filedAt: DateTime.parse(json['filedAt'] as String).toLocal(),
    resolvedAt: DateTime.tryParse(
      json['resolvedAt'] as String? ?? '',
    )?.toLocal(),
    hasShipped: json['hasShipped'] as bool? ?? false,
    changeSummary: json['changeSummary'] as String?,
    tokens: json['tokens'] as int?,
  );

  Map<String, Object?> toJson() => {
    'feedbackId': feedbackId,
    'area': area.name,
    'app': app,
    'measure': measure,
    'unit': unit,
    'before': before,
    'after': after,
    'filedAt': filedAt.toUtc().toIso8601String(),
    'resolvedAt': resolvedAt?.toUtc().toIso8601String(),
    'hasShipped': hasShipped,
    'changeSummary': changeSummary,
    'tokens': tokens,
  };
}

/// The **Improve itself** switch, why it holds back, and the passes so far.
class const SelfImprovementStatus({
  final bool isOn = false,

  /// When it was last turned on. Passes before it do not count against it.
  final DateTime? turnedOnAt,

  /// Why no pass starts now. Also why it turned itself off.
  final String? holdingBack,
  final ClaudePlanLimits? limits,

  /// Newest first.
  final List<ImprovementPass> passes = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => SelfImprovementStatus(
    isOn: json['isOn'] as bool? ?? false,
    turnedOnAt: DateTime.tryParse(
      json['turnedOnAt'] as String? ?? '',
    )?.toLocal(),
    holdingBack: json['holdingBack'] as String?,
    limits: json['limits'] == null
        ? null
        : ClaudePlanLimits.fromJson(json['limits'] as Map<String, dynamic>),
    passes: [
      for (final pass in json['passes'] as List<dynamic>? ?? const [])
        ImprovementPass.fromJson(pass as Map<String, dynamic>),
    ],
  );

  Map<String, Object?> toJson() => {
    'isOn': isOn,
    'turnedOnAt': turnedOnAt?.toUtc().toIso8601String(),
    'holdingBack': holdingBack,
    'limits': limits?.toJson(),
    'passes': [for (final pass in passes) pass.toJson()],
  };
}
