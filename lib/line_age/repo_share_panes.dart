import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/painting.dart';

import 'line_age_directory_groups.dart';
import 'line_age_histogram_pane.dart';
import 'line_age_report.dart';
import 'line_age_y_tick_label.dart';

/// Each repo's share of one month's lines across the fleet, as a 100% stacked
/// area: one band per repo, largest repo (first in the legend) at the bottom.
/// A month with no lines has nothing to split, so the area breaks there.
abstract class const RepoSharePane({
  required super.report,
  required super.geometry,
  required super.columns,
  required super.emphasis,
  required final LineAgeDirectoryLegend legend,
  @override required final Rect plot,
  @override required final double titleY,
}) extends LineAgeHistogramPane {
  this : super(scale: wholeScale);

  static const wholeScale = EChartValueScale(
    min: 0,
    max: 1,
    ticks: [0, 0.25, 0.5, 0.75, 1],
  );

  /// Lines each repo holds in [month]; repos missing from the map hold none.
  Map<String, int> linesByRepoIn(LineAgeMonth month);

  @override
  LineAgeYTickLabel yTickLabel(double tick) => LineAgeYTickLabel.percent(tick);

  @override
  void paintAlongMonths(Canvas canvas) {
    final List<LineAgeMonth> timeline = report.timelineMonths;
    final List<List<double>?> boundariesByMonth = timeline.mapL(
      _stackedShareBoundaries,
    );
    var runStart = 0;
    while (runStart < timeline.length) {
      if (boundariesByMonth[runStart] == null) {
        runStart++;
        continue;
      }
      var runEnd = runStart;
      while (runEnd + 1 < timeline.length &&
          boundariesByMonth[runEnd + 1] != null) {
        runEnd++;
      }
      _paintRepoBandsAcrossMonths(
        canvas,
        firstMonthIndex: runStart,
        lastMonthIndex: runEnd,
        boundariesByMonth: boundariesByMonth,
      );
      runStart = runEnd + 1;
    }
  }

  /// Repo whose band is under [position]: the nearest month's column, then
  /// the band at that height. Null outside the plot or on a blank month.
  String? repoAt(Offset position) {
    final List<LineAgeMonth> timeline = report.timelineMonths;
    if (timeline.isEmpty || !plot.contains(position)) return null;
    final int monthIndex =
        ((position.dx - columns.centerAt(0)) / (columns.width + columns.gap))
            .round()
            .clamp(0, timeline.length - 1);
    final List<double>? boundaries = _stackedShareBoundaries(
      timeline[monthIndex],
    );
    if (boundaries == null) return null;
    // The plot's top edge is share 1, which only the top band's upper
    // boundary reaches; nudge it inside that band.
    final double share = math.min(
      (plot.bottom - position.dy) / plot.height,
      0.999999,
    );
    for (
      var repoIndex = 0;
      repoIndex < legend.orderedKeys.length;
      repoIndex++
    ) {
      if (share >= boundaries[repoIndex] && share < boundaries[repoIndex + 1]) {
        return legend.orderedKeys[repoIndex];
      }
    }
    return null;
  }

  /// Cumulative shares in legend order: repo `k`'s band runs from entry `k`
  /// to entry `k + 1`. Null when [month] has no lines.
  List<double>? _stackedShareBoundaries(LineAgeMonth month) {
    final Map<String, int> linesByRepo = linesByRepoIn(month);
    final int monthTotal = legend.orderedKeys.fold(
      0,
      (sum, repo) => sum + (linesByRepo[repo] ?? 0),
    );
    if (monthTotal == 0) return null;
    var cumulativeLines = 0;
    return [
      0,
      for (final repo in legend.orderedKeys)
        (cumulativeLines += linesByRepo[repo] ?? 0) / monthTotal,
    ];
  }

  /// Each band is flat across its month's column and slopes across the gap
  /// to the next, so a single month still shows as a block.
  void _paintRepoBandsAcrossMonths(
    Canvas canvas, {
    required int firstMonthIndex,
    required int lastMonthIndex,
    required List<List<double>?> boundariesByMonth,
  }) {
    final List<String> repos = legend.orderedKeys;
    for (var repoIndex = 0; repoIndex < repos.length; repoIndex++) {
      final path = Path();
      for (
        var monthIndex = firstMonthIndex;
        monthIndex <= lastMonthIndex;
        monthIndex++
      ) {
        final double upperY = _yAtShare(
          boundariesByMonth[monthIndex]![repoIndex + 1],
        );
        final double left = columns.leftAt(monthIndex);
        if (monthIndex == firstMonthIndex) {
          path.moveTo(left, upperY);
        } else {
          path.lineTo(left, upperY);
        }
        path.lineTo(columns.rightAt(monthIndex), upperY);
      }
      for (
        var monthIndex = lastMonthIndex;
        monthIndex >= firstMonthIndex;
        monthIndex--
      ) {
        final double lowerY = _yAtShare(
          boundariesByMonth[monthIndex]![repoIndex],
        );
        path
          ..lineTo(columns.rightAt(monthIndex), lowerY)
          ..lineTo(columns.leftAt(monthIndex), lowerY);
      }
      path.close();
      final String repo = repos[repoIndex];
      canvas.drawPath(
        path,
        Paint()
          ..color = legend
              .colorForKey(repo)
              .withValues(alpha: emphasis.isEmphasized(repo) ? 0.85 : 0.18),
      );
    }
  }

  double _yAtShare(double share) => geometry.yInPlot(plot, share, scale.max);
}

/// Share of each month's project size (month-end lines) held by each repo.
class const ProjectSizeSharePane({
  required super.report,
  required super.geometry,
  required super.columns,
  required super.emphasis,
  required super.legend,
  required super.plot,
  required super.titleY,
}) extends RepoSharePane {
  @override
  String get title => 'Share of project size at month-end';

  @override
  Map<String, int> linesByRepoIn(LineAgeMonth month) => {
    for (final MapEntry(key: repo, value: projectSize)
        in report.projectSizeByRepo.entries)
      repo: projectSize.at(month.month) ?? 0,
  };
}

/// Share of each month's last-touched lines held by each repo.
class const LastTouchedSharePane({
  required super.report,
  required super.geometry,
  required super.columns,
  required super.emphasis,
  required super.legend,
  required super.plot,
  required super.titleY,
}) extends RepoSharePane {
  @override
  String get title => 'Share of lines last touched each month';

  @override
  Map<String, int> linesByRepoIn(LineAgeMonth month) => {
    for (final stack in legend.stacksForMonth(month))
      stack.key: stack.lineCount,
  };
}
