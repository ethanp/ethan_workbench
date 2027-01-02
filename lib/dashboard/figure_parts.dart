import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_apps.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';

/// One part of a figure: an app, a step, an outcome. It is a layer or a line of
/// a chart, and a stretch of a bar.
class const FigurePart({
  required final String name,
  required final Color color,

  /// By the hour or day each begins.
  required final Map<DateTime, double> values,

  /// Names the part in place of [name] where there is one.
  final Uint8List? iconPngBytes,

  /// A dotted line of [color].
  final double? limit,
}) {
  factory of(
    MeasureSeries series, {
    required String name,
    required Color color,
    required DashboardRange range,
    required DateTime now,
    Uint8List? iconPngBytes,
    double? limit,
  }) => FigurePart(
    name: name,
    color: color,
    iconPngBytes: iconPngBytes,
    limit: limit ?? series.limit,
    values: {
      for (final point in range.points(series, now)) point.start: point.value,
    },
  );
}

/// A measure over a range, split into [parts].
class const FigureParts({
  required final DashboardMeasure measure,

  /// Bottom to top, or left to right.
  required final List<FigurePart> parts,

  /// The hours or days told, oldest first.
  required final List<DateTime> starts,
}) {
  /// More layers than this cannot be told apart, so the smallest become one.
  static const _mostLayers = 7;

  /// The apps of [series], the one with the most at the bottom. With [isAdded]
  /// the smallest of many are added into one part.
  factory byApp(
    Iterable<MeasureSeries> series, {
    required DashboardMeasure measure,
    required DashboardApps apps,
    required DashboardRange range,
    required DateTime now,
    bool isAdded = true,
  }) {
    final List<FigurePart> byApp = [
      for (final each in series)
        FigurePart.of(
          each,
          // A shared package goes by its folder.
          name: each.subject!.contains('_')
              ? each.subject!
              : each.subject!.capitalize,
          color: apps.colorOf(each.subject!),
          iconPngBytes: apps.iconOf(each.subject!),
          range: range,
          now: now,
        ),
    ].where((part) => part.values.isNotEmpty).toList();
    final List<DateTime> starts = _startsOf(byApp, measure, range, now);
    final List<FigurePart> largestFirst = byApp.sorted((left, right) {
      final int byNewest = (right.values[starts.last] ?? 0).compareTo(
        left.values[starts.last] ?? 0,
      );
      return byNewest != 0
          ? byNewest
          : right.values.values.sum.compareTo(left.values.values.sum);
    });
    if (!isAdded || byApp.length <= _mostLayers) {
      return FigureParts(measure: measure, parts: largestFirst, starts: starts);
    }
    final List<FigurePart> smallest = largestFirst.sublist(_mostLayers - 1);
    return FigureParts(
      measure: measure,
      starts: starts,
      parts: [
        ...largestFirst.take(_mostLayers - 1),
        FigurePart(
          name: '${smallest.length} others',
          color: EColors.textMuted,
          values: {
            for (final start in starts)
              start: smallest.map((part) => part.values[start] ?? 0).sum,
          },
        ),
      ],
    );
  }

  /// [parts] as given, without those that have no figure in the range.
  factory inOrder(
    List<FigurePart> parts, {
    required DashboardMeasure measure,
    required DashboardRange range,
    required DateTime now,
  }) {
    final List<FigurePart> shown = [
      for (final part in parts)
        if (part.values.isNotEmpty) part,
    ];
    return FigureParts(
      measure: measure,
      parts: shown,
      starts: _startsOf(shown, measure, range, now),
    );
  }

  /// The median time from message to installed, each day's split as the mean of
  /// that day was, so that the parts add up to the figure told everywhere else.
  /// The last part of the way is at the bottom.
  factory ofInstallTime(
    DashboardReport report, {
    required DashboardRange range,
    required DateTime now,
  }) {
    final Map<DateTime, double> medians = {
      for (final series in report.seriesFor(
        DashboardMeasure.messageToInstalled,
      ))
        for (final point in range.points(series, now)) point.start: point.value,
    };
    final Map<String, Map<DateTime, double>> means = {
      for (final series in report.seriesFor(DashboardMeasure.installTimePart))
        series.subject!: {
          for (final point in range.points(series, now))
            if (medians.containsKey(point.start)) point.start: point.value,
        },
    };
    double scaled(DateTime start, double mean) {
      final double whole = means.values.map((part) => part[start] ?? 0).sum;
      return whole == 0 ? 0 : mean / whole * medians[start]!;
    }

    return FigureParts.inOrder(
      [
        for (final part in InstallTimePart.values.reversed)
          FigurePart(
            name: part.title,
            color: part.color,
            values: {
              for (final MapEntry(key: start, value: mean)
                  in (means[part.name] ?? const <DateTime, double>{}).entries)
                start: scaled(start, mean),
            },
          ),
      ],
      measure: DashboardMeasure.installTimePart,
      range: range,
      now: now,
    );
  }

  /// A day with no record of a figure that adds up is a day of none, so each
  /// one up to now is told. Any other figure is only known where it was read.
  static List<DateTime> _startsOf(
    List<FigurePart> parts,
    DashboardMeasure measure,
    DashboardRange range,
    DateTime now,
  ) {
    final List<DateTime> recorded = {
      for (final part in parts) ...part.values.keys,
    }.sorted((left, right) => left.compareTo(right));
    if (recorded.isEmpty || measure.aggregation != MeasureAggregation.sum) {
      return recorded;
    }
    return [
      for (
        DateTime start = range.startOf(recorded.first);
        !start.isAfter(now);
        start = range.after(start)
      )
        start,
    ];
  }

  bool get isEmpty => parts.isEmpty;

  double totalAt(DateTime start) =>
      parts.map((part) => part.values[start] ?? 0).sum;

  double get highestTotal => starts.map(totalAt).fold(0, max);

  double get highestValue =>
      parts.expand((part) => part.values.values).fold(0, max);
}
