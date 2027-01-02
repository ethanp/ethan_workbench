import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_report.dart';
import 'dashboard_style.dart';

/// Where a measure stands on its newest day, and where it stood when a range
/// began.
class const MeasureTrend({
  required final DashboardMeasure measure,
  required final DateTime day,
  required final double latest,

  /// On the first day of the range that has a figure; null when [day] is that
  /// day.
  required final double? before,
}) {
  /// From here up a change is told in a color.
  static const _notableShare = 0.1;

  /// That of [series] of one measure, added up day by day; null without any.
  /// A [range] of a day compares with the day before.
  static MeasureTrend? of(
    Iterable<MeasureSeries> series, {
    required DashboardRange range,
    required DateTime now,
  }) {
    final Map<DateTime, double> totals = {};
    for (final each in series) {
      for (final point in each.days) {
        totals.update(
          point.start,
          (total) => total + point.value,
          ifAbsent: () => point.value,
        );
      }
    }
    if (totals.isEmpty) return null;
    final List<DateTime> days = totals.keys.sorted(
      (left, right) => left.compareTo(right),
    );
    final DateTime from = DateTime(
      now.year,
      now.month,
      now.day - range.length.inDays,
    );
    final DateTime? first = days
        .where((day) => !day.isBefore(from) && day.isBefore(days.last))
        .firstOrNull;
    return MeasureTrend(
      measure: series.first.measure,
      day: days.last,
      latest: totals[days.last]!,
      before: totals[first],
    );
  }

  String get figure => measure.figure(latest);

  /// Such as `was 1.2 s`; null when it reads the same as now.
  String? get wasCaption {
    if (before == null || measure.figure(before!) == figure) return null;
    return 'was ${measure.figure(before!)}';
  }

  /// [figure] and [wasCaption], such as `1.9 s, was 1.2 s`.
  String get caption => [figure, ?wasCaption].join(', ');

  /// How much higher it is than [before], as a share of it.
  double get rise =>
      before == null || before == 0 ? 0 : (latest - before!) / before!;

  bool get isNotable => rise.abs() >= _notableShare;

  /// Green when notably better and orange when notably worse; null otherwise,
  /// and for the processor, which follows what happens to be running.
  Color? get color {
    if (!isNotable || measure.unit == '%') return null;
    final bool isBetter = measure == DashboardMeasure.freeDisk
        ? rise > 0
        : rise < 0;
    return isBetter ? EColors.success : EColors.warning;
  }
}
