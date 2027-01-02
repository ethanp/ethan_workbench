import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../factory/factory_hold.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';
import 'measure_trend.dart';
import 'parts_chart_section.dart';

/// What the figures of [report] say over [range], in a few words.
class const DashboardFindings({
  required final DashboardReport report,
  required final DashboardRange range,
  required final DateTime now,
}) {
  MeasureTrend? trendOf(DashboardMeasure measure) =>
      MeasureTrend.of(report.seriesFor(measure), range: range, now: now);

  /// How a figure stands and where it stood, such as `43 min, was 1 h 35`. An
  /// app over its limit is said first.
  DashboardFinding of(DashboardMeasure measure) {
    if (_overLimitOf(measure) case final overLimit?) return overLimit;
    final MeasureTrend? trend = trendOf(measure);
    if (trend == null) return DashboardFinding.none;
    return DashboardFinding(trend.caption, color: trend.color);
  }

  DashboardFinding? _overLimitOf(DashboardMeasure measure) {
    final MeasureSeries? worst = maxBy(
      report.seriesFor(measure).where((series) => series.isOverLimit),
      (series) => series.latest! / series.limit!,
    );
    if (worst == null) return null;
    return DashboardFinding(
      [
        if (worst.subject case final app?) app.capitalize,
        '${measure.figure(worst.latest!)}, limit ${measure.figure(worst.limit!)}',
      ].join(' '),
      color: EColors.warning,
    );
  }

  /// A count that grows through the day stands beside the whole day before it,
  /// so neither is called better.
  String countToday(DashboardMeasure measure) {
    final double today = _addedOn(now, measure);
    final double yesterday = _addedOn(
      DateTime(now.year, now.month, now.day - 1),
      measure,
    );
    return [
      '${measure.figure(today)} today',
      if (yesterday > 0) '${measure.figure(yesterday)} yesterday',
    ].join(', ');
  }

  double _addedOn(DateTime day, DashboardMeasure measure) => report
      .seriesFor(measure)
      .expand((series) => series.days)
      .where((point) => DateUtils.isSameDay(point.start, day))
      .map((point) => point.value)
      .sum;

  /// The app of [measure] with the most on its newest day; null without any.
  MeasureSeries? most(DashboardMeasure measure) {
    final DateTime? day = trendOf(measure)?.day;
    return maxBy(
      report
          .seriesFor(measure)
          .where((series) => series.days.lastOrNull?.start == day),
      (series) => series.latest!,
    );
  }

  /// The memory of all apps, and the one that uses the most of it.
  DashboardFinding get memory {
    const DashboardMeasure measure = DashboardMeasure.appMemory;
    final MeasureSeries? largest = most(measure);
    if (largest == null) return DashboardFinding.none;
    return _overLimitOf(measure) ??
        DashboardFinding(
          '${trendOf(measure)!.figure}, ${largest.subject!.capitalize} uses most',
        );
  }

  /// The app that came to open the slowest over the range; null when none did
  /// by a difference to notice.
  ({String app, MeasureTrend trend})? get slowedApp {
    final List<({String app, MeasureTrend trend})> slowed = [
      for (final series in report.seriesFor(DashboardMeasure.appStartup))
        if (MeasureTrend.of([series], range: range, now: now) case final trend?
            when trend.isNotable &&
                trend.latest - (trend.before ?? trend.latest) >= 0.1)
          (app: series.subject!, trend: trend),
    ];
    return maxBy(slowed, (each) => each.trend.rise);
  }

  DashboardFinding get startup {
    const DashboardMeasure measure = DashboardMeasure.appStartup;
    if (_overLimitOf(measure) case final overLimit?) return overLimit;
    if (slowedApp case (:final app, :final trend)) {
      return DashboardFinding(
        '${app.capitalize} ${trend.caption}',
        color: trend.color,
      );
    }
    final MeasureSeries? slowest = maxBy(
      report.seriesFor(measure),
      (series) => series.latest ?? 0,
    );
    if (slowest?.latest == null) {
      return DashboardFinding.none;
    }
    return DashboardFinding(
      '${slowest!.subject!.capitalize} is slowest, '
      '${measure.figure(slowest.latest!)}',
    );
  }

  DashboardFinding get deploys {
    final double failed = _addedOn(now, DashboardMeasure.deployFailures);
    final double worked = _addedOn(now, DashboardMeasure.deploysWorked);
    if (failed + worked == 0) return const DashboardFinding('None today');
    return DashboardFinding(
      '${failed.round()} of ${(failed + worked).round()} failed today',
      color: failed > 0 ? EColors.warning : null,
    );
  }

  double? get freeDiskGB =>
      report.room?.freeDiskGB ?? trendOf(DashboardMeasure.freeDisk)?.latest;

  /// Such as `44 GB free, 9 less this week`.
  DashboardFinding get disk {
    final double? free = freeDiskGB;
    if (free == null) return DashboardFinding.none;
    final MeasureTrend? trend = trendOf(DashboardMeasure.freeDisk);
    final int change = trend?.before == null
        ? 0
        : (free - trend!.before!).round();
    return DashboardFinding(
      [
        '${free.round()} GB free',
        if (change != 0)
          '${change.abs()} ${change < 0 ? 'less' : 'more'} '
              '${range == DashboardRange.day ? 'than yesterday' : 'this ${range.label.toLowerCase()}'}',
      ].join(', '),
      color: free < FactoryHold.leastFreeDiskGB ? EColors.danger : trend?.color,
    );
  }
}
