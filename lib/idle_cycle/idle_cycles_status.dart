/// What the Campaigns card shows of the idle cycles, and Claude's own plan
/// limits. The home server reads the limits too, in the Dashboard's snapshot.
library;

enum ImprovementArea({
  required final String title,

  /// Whether its figure counts what the code holds now, rather than measuring
  /// what happened over some days.
  final bool isCount = false,
}) {
  performance(title: 'Performance'),
  domainDesign(title: 'Domain design', isCount: true),
  testValue(title: 'Test value'),
  uiCleanliness(title: 'UI cleanliness', isCount: true),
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

  /// The 5-hour limit must be under this for a cycle to start.
  static const _sessionRoom = 50;

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static final _sessionLine = RegExp(r'Current session: ([\d.]+)% used');

  /// `Current week (all models): 2% used · day 1 of 7 · resets Jan 8 at 10am
  /// (...)`. The date is left out when it is today, and older versions do not
  /// say the day of the week.
  static final _weekLine = RegExp(
    r'Current week \(all models\): ([\d.]+)% used(?: · [^·\n]+)*? · resets '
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
      (100 - weeklyResetsAt.difference(now).inMinutes * 100 / _week.inMinutes)
          .clamp(0, 100)
          .toDouble();

  /// Why these limits leave no room for a cycle at [now]; null when they do.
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

/// One idle cycle: the campaign the factory commissioned, and what came of it.
class const IdleCycle({
  required final String campaignId,
  required final ImprovementArea area,

  /// The app's folder under `Flutter/`; null for the factory.
  required final String? app,

  /// What was measured, such as `test time a day`, and its [unit].
  required final String measure,
  required final String unit,
  required final double before,

  /// The figure a week after its change shipped; null until then, and when it
  /// could not be read.
  final double? after,
  required final DateTime startedAt,
  final DateTime? finishedAt,

  /// Whether it changed anything that was installed.
  final bool hasShipped = false,

  /// Of all its sessions.
  final int tokens = 0,

  /// Whether the campaign has been told how its change turned out.
  final bool isOutcomeReported = false,
}) {
  /// How long after its change shipped the figure is read again.
  static const settlesAfter = Duration(days: 7);

  /// A figure still missing by then is not waited for any longer.
  static const _unreadAfter = Duration(days: 14);

  bool get isUnderWay => finishedAt == null;

  /// Every figure a cycle takes up is one where less is better.
  bool get hasImproved => after != null && after! < before;

  bool isSettlingAt(DateTime now) =>
      hasShipped &&
      !isOutcomeReported &&
      now.difference(finishedAt!) < _unreadAfter;

  /// Whether it is known by [now] if it paid off: it shipped nothing, or its
  /// figure was read or given up on.
  bool isJudgedAt(DateTime now) =>
      !isUnderWay && (!hasShipped || after != null || !isSettlingAt(now));

  String figureCaption(double value) => [
    value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1),
    if (unit.isNotEmpty) unit,
  ].join(' ');

  IdleCycle patched({
    DateTime? finishedAt,
    bool? hasShipped,
    int? tokens,
    double? after,
    bool? isOutcomeReported,
  }) => IdleCycle(
    campaignId: campaignId,
    area: area,
    app: app,
    measure: measure,
    unit: unit,
    before: before,
    after: after ?? this.after,
    startedAt: startedAt,
    finishedAt: finishedAt ?? this.finishedAt,
    hasShipped: hasShipped ?? this.hasShipped,
    tokens: tokens ?? this.tokens,
    isOutcomeReported: isOutcomeReported ?? this.isOutcomeReported,
  );

  factory fromJson(Map<String, dynamic> json) => IdleCycle(
    campaignId: json['campaignId'] as String,
    area: ImprovementArea.values.byName(json['area'] as String),
    app: json['app'] as String?,
    measure: json['measure'] as String,
    unit: json['unit'] as String,
    before: (json['before'] as num).toDouble(),
    after: (json['after'] as num?)?.toDouble(),
    startedAt: DateTime.parse(json['startedAt'] as String).toLocal(),
    finishedAt: DateTime.tryParse(json['finishedAt'] as String? ?? '')
        ?.toLocal(),
    hasShipped: json['hasShipped'] as bool? ?? false,
    tokens: json['tokens'] as int? ?? 0,
    isOutcomeReported: json['isOutcomeReported'] as bool? ?? false,
  );

  Map<String, Object?> toJson() => {
    'campaignId': campaignId,
    'area': area.name,
    'app': app,
    'measure': measure,
    'unit': unit,
    'before': before,
    'after': after,
    'startedAt': startedAt.toUtc().toIso8601String(),
    'finishedAt': finishedAt?.toUtc().toIso8601String(),
    'hasShipped': hasShipped,
    'tokens': tokens,
    'isOutcomeReported': isOutcomeReported,
  };
}

/// The **Improve the factory when idle** switch, why it holds back, and the
/// cycles so far.
class const IdleCyclesStatus({
  final bool isOn = false,

  /// When it was last turned on. Cycles before it do not count against it.
  final DateTime? turnedOnAt,

  /// Why no cycle starts now. Also why it turned itself off.
  final String? holdingBack,
  final ClaudePlanLimits? limits,

  /// Newest first.
  final List<IdleCycle> cycles = const [],
}) {
  static const _accountedFor = Duration(days: 28);

  List<IdleCycle> _pastFourWeeks(DateTime now) => [
    for (final cycle in cycles)
      if (now.difference(cycle.startedAt) < _accountedFor) cycle,
  ];

  /// What the past four weeks' cycles used and came to; null without any.
  String? accountAt(DateTime now) {
    final List<IdleCycle> recent = _pastFourWeeks(now);
    if (recent.isEmpty) return null;
    final int tokens = recent.fold(0, (sum, cycle) => sum + cycle.tokens);
    final int improved = recent.where((cycle) => cycle.hasImproved).length;
    final int toJudge = recent.where((cycle) => !cycle.isJudgedAt(now)).length;
    return [
      'Past 4 weeks: ${recent.length} ${recent.length == 1 ? 'cycle' : 'cycles'}',
      '${(tokens / 1e6).toStringAsFixed(1)}M tokens',
      '$improved improved ${improved == 1 ? 'its' : 'their'} figure',
      if (toJudge > 0) '$toJudge not yet known',
    ].join(' · ');
  }

  /// Whether, on for four weeks, fewer than half of the cycles whose result is
  /// known improved their figure.
  bool isPoorValueAt(DateTime now) {
    final DateTime? since = turnedOnAt;
    if (!isOn || since == null || now.difference(since) < _accountedFor) {
      return false;
    }
    final List<IdleCycle> judged = [
      for (final cycle in _pastFourWeeks(now))
        if (cycle.isJudgedAt(now)) cycle,
    ];
    return judged.isNotEmpty &&
        judged.where((cycle) => cycle.hasImproved).length * 2 < judged.length;
  }

  factory fromJson(Map<String, dynamic> json) => IdleCyclesStatus(
    isOn: json['isOn'] as bool? ?? false,
    turnedOnAt: DateTime.tryParse(json['turnedOnAt'] as String? ?? '')
        ?.toLocal(),
    holdingBack: json['holdingBack'] as String?,
    limits: json['limits'] == null
        ? null
        : ClaudePlanLimits.fromJson(json['limits'] as Map<String, dynamic>),
    cycles: [
      for (final cycle in json['cycles'] as List<dynamic>? ?? const [])
        IdleCycle.fromJson(cycle as Map<String, dynamic>),
    ],
  );

  Map<String, Object?> toJson() => {
    'isOn': isOn,
    'turnedOnAt': turnedOnAt?.toUtc().toIso8601String(),
    'holdingBack': holdingBack,
    'limits': limits?.toJson(),
    'cycles': [for (final cycle in cycles) cycle.toJson()],
  };
}
