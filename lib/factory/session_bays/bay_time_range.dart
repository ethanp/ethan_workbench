import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';

/// The stretch of time the session bays chart shows, from [from] until [to].
class const BayTimeRange({
  required final DateTime from,
  required final DateTime to,
}) {
  /// The least the handles can be drawn together to.
  static const shortest = Duration(hours: 1);

  Duration get length => to.difference(from);

  DateTime get middle => from.add(length ~/ 2);

  bool contains(BayTimeRange other) =>
      !other.from.isBefore(from) && !other.to.isAfter(to);

  bool touches(DateTime start, DateTime end) =>
      end.isAfter(from) && start.isBefore(to);

  /// Moved by [by] as a whole, stopping at either end of [limits].
  BayTimeRange shifted(Duration by, {required BayTimeRange limits}) {
    final DateTime start = from.add(by);
    if (length >= limits.length || start.isBefore(limits.from)) {
      return BayTimeRange(
        from: limits.from,
        to: length >= limits.length ? limits.to : limits.from.add(length),
      );
    }
    if (start.add(length).isAfter(limits.to)) {
      return BayTimeRange(from: limits.to.subtract(length), to: limits.to);
    }
    return BayTimeRange(from: start, to: start.add(length));
  }

  /// With its older end at [time], no nearer the other than [shortest].
  BayTimeRange startingAt(DateTime time, {required BayTimeRange limits}) {
    final DateTime latest = to.subtract(shortest);
    final DateTime start = time.isAfter(latest) ? latest : time;
    return BayTimeRange(
      from: start.isBefore(limits.from) ? limits.from : start,
      to: to,
    );
  }

  /// With its newer end at [time], no nearer the other than [shortest].
  BayTimeRange endingAt(DateTime time, {required BayTimeRange limits}) {
    final DateTime earliest = from.add(shortest);
    final DateTime end = time.isBefore(earliest) ? earliest : time;
    return BayTimeRange(
      from: from,
      to: end.isAfter(limits.to) ? limits.to : end,
    );
  }

  /// What the time rail covers while this is shown: several times as much, so
  /// that the handles stay easy to grab, but nothing outside [limits].
  BayTimeRange railWithin(BayTimeRange limits) {
    const int timesAsLong = 6;
    const Duration least = Duration(hours: 24);
    final Duration wanted = length * timesAsLong;
    final Duration span = wanted < least ? least : wanted;
    return BayTimeRange(
      from: middle.subtract(span ~/ 2),
      to: middle.add(span - span ~/ 2),
    ).shifted(Duration.zero, limits: limits);
  }

  /// Such as `Tue 3:10 PM – now`, with dates once weekdays would repeat.
  String caption({required DateTime now}) {
    final bool isWithinWeek = now.difference(from) < const Duration(days: 6);
    final bool isLong = length > const Duration(days: 4);
    String moment(DateTime time) {
      final DateTime local = time.toLocal();
      final String clockTime = DateFormat('h:mm a').format(local);
      if (isLong) return DateFormat('MMM d').format(local);
      if (local.startOfDay == now.toLocal().startOfDay) return clockTime;
      return '${DateFormat(isWithinWeek ? 'EEE' : 'MMM d').format(local)} '
          '$clockTime';
    }

    return '${moment(from)} – ${to.isBefore(now) ? moment(to) : 'now'}';
  }

  @override
  bool operator ==(Object other) =>
      other is BayTimeRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// What was asked to be shown, which the passing of time keeps up with.
abstract interface class ShownTime {
  /// [limits] run from the oldest thing on record until now.
  BayTimeRange within(BayTimeRange limits);
}

/// A useful length of time until now, one press each.
enum QuickRange({required final String label, required final Duration? length})
    implements ShownTime {
  hours3(label: '3h', length: Duration(hours: 3)),
  hours12(label: '12h', length: Duration(hours: 12)),
  hours24(label: '24h', length: Duration(hours: 24)),
  hours72(label: '72h', length: Duration(hours: 72)),
  week(label: '1w', length: Duration(days: 7)),
  month(label: '1m', length: Duration(days: 30)),
  year(label: '1y', length: Duration(days: 365)),

  /// Everything on record.
  all(label: 'All', length: null);

  @override
  BayTimeRange within(BayTimeRange limits) => length == null
      ? limits
      : BayTimeRange(
          from: limits.to.subtract(length!),
          to: limits.to,
        ).shifted(Duration.zero, limits: limits);
}

/// A stretch set by hand.
class const HandSetTime({
  required final Duration length,

  /// Null while it runs until now, whenever that is.
  required final DateTime? endedAt,
}) implements ShownTime {
  factory of(BayTimeRange range, {required DateTime now}) => HandSetTime(
    length: range.length,
    endedAt: range.to.isBefore(now) ? range.to : null,
  );

  @override
  BayTimeRange within(BayTimeRange limits) {
    final DateTime end = endedAt ?? limits.to;
    return BayTimeRange(
      from: end.subtract(length),
      to: end,
    ).shifted(Duration.zero, limits: limits);
  }
}
