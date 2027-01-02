import 'package:collection/collection.dart';
import 'package:intl/intl.dart';

import '../factory_timeline.dart';
import 'bay_time_range.dart';

/// How long one row of the totals is.
enum BucketLength({required final String _format}) {
  sixHours(format: 'h a'),
  day(format: 'EEE d'),
  week(format: 'MMM d'),
  month(format: 'MMM');

  static const _mostRows = 32;

  /// The shortest that leaves each row tall enough to read.
  static BucketLength fitting(BayTimeRange range) {
    final int days = range.length.inHours ~/ 24;
    if (days <= 4) return sixHours;
    if (days < _mostRows) return day;
    return days < _mostRows * DateTime.daysPerWeek ? week : month;
  }

  DateTime _startOf(DateTime time) => switch (this) {
    sixHours => DateTime(time.year, time.month, time.day, time.hour ~/ 6 * 6),
    day => DateTime(time.year, time.month, time.day),
    week => DateTime(time.year, time.month, time.day - time.weekday + 1),
    month => DateTime(time.year, time.month),
  };

  /// By the calendar, so that a daylight saving change moves no later row.
  DateTime _after(DateTime start) => switch (this) {
    sixHours => DateTime(
      start.year,
      start.month,
      start.day,
      start.hour ~/ 6 * 6 + 6,
    ),
    day => DateTime(start.year, start.month, start.day + 1),
    week => DateTime(start.year, start.month, start.day + 7),
    month => DateTime(start.year, start.month + 1),
  };

  String labelOf(DateTime start) =>
      (this == sixHours && start.hour == 0 ? day : this)._name(start);

  String _name(DateTime start) => DateFormat(_format).format(start);

  /// The buckets [range] touches, oldest first, each whole.
  List<BayTimeRange> covering(BayTimeRange range) {
    final List<BayTimeRange> buckets = [];
    DateTime start = _startOf(range.from.toLocal());
    while (start.isBefore(range.to)) {
      final DateTime end = _after(start);
      buckets.add(BayTimeRange(from: start, to: end));
      start = end;
    }
    return buckets;
  }
}

/// How long sessions had a bay in each of a row of stretches of time, by app.
class BusyTime._(final List<Map<String, Duration>> _byStretch) {
  /// [stretches] are oldest first, each beginning where the one before ends.
  factory of(Iterable<TimelineBar> sessions, List<BayTimeRange> stretches) {
    final List<Map<String, Duration>> byStretch = [
      for (final _ in stretches) {},
    ];
    for (final session in sessions) {
      final int first = stretches.lowerBoundBy(
        BayTimeRange(from: session.startedAt, to: session.startedAt),
        (stretch) => stretch.to,
      );
      for (int index = first; index < stretches.length; index++) {
        final BayTimeRange stretch = stretches[index];
        if (!stretch.from.isBefore(session.until)) break;
        final DateTime from = session.startedAt.isAfter(stretch.from)
            ? session.startedAt
            : stretch.from;
        final DateTime to = session.until.isBefore(stretch.to)
            ? session.until
            : stretch.to;
        if (!to.isAfter(from)) continue;
        byStretch[index].update(
          session.app,
          (busy) => busy + to.difference(from),
          ifAbsent: () => to.difference(from),
        );
      }
    }
    return BusyTime._(byStretch);
  }

  /// In the order of the apps' names, so that a color keeps its place.
  List<MapEntry<String, Duration>> byAppIn(int stretch) =>
      _byStretch[stretch].entries.sortedBy((busy) => busy.key);
}
