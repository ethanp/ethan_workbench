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

  /// The 5-hour limit must be under this for the factory to start work itself.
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

  /// Why these limits leave no room at [now] for work the factory starts itself,
  /// such as a campaign's; null when they do.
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
