import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'line_age_directory_groups.dart';
import 'line_age_histogram_emphasis.dart';
import 'line_age_histogram_geometry.dart';
import 'line_age_report.dart';
import 'line_age_selected_month_and_years.dart';
import 'repo_share_panes.dart';

/// Fleet only: each repo's share of project size, then of last-touched lines,
/// month by month. Same gutters and month columns as the histogram above it,
/// so months line up down the screen. Hovering a repo's band reports it, so
/// the screen can highlight that repo in every chart and the legend.
class const RepoSharesChart({
  required final LineAgeReport report,
  required final LineAgeDirectoryLegend legend,
  required final String? selectedMonth,
  required final String? emphasizedRepo,

  /// Pointer over a repo's band; null when it leaves the bands.
  required final ValueChanged<String?> onRepoHovered,
}) extends StatelessWidget {
  static const height = 560.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final layout = _RepoShareLayout(
            size: constraints.biggest,
            report: report,
            legend: legend,
            emphasis: LineAgeHistogramEmphasis(
              hoveredMonth: null,
              selectedMonth: selectedMonth,
              emphasizedDirectory: emphasizedRepo,
            ),
          );
          return MouseRegion(
            onHover: (event) =>
                onRepoHovered(layout.repoAt(event.localPosition)),
            onExit: (_) => onRepoHovered(null),
            child: CustomPaint(
              painter: _RepoSharesPainter(layout),
              child: const SizedBox.expand(),
            ),
          );
        },
      ),
    );
  }
}

/// Both share panes laid out for one canvas size; painting and hover read
/// the same panes, so a hovered band is the one drawn under the pointer.
class _RepoShareLayout({
  required final Size size,
  required final LineAgeReport report,
  required final LineAgeDirectoryLegend legend,
  required final LineAgeHistogramEmphasis emphasis,
}) {
  /// Rotated month names under each pane; matches the histogram's gap
  /// between its panes.
  static const _monthNamesHeight = LineAgeHistogramGeometry.sizeMonthAxisHeight;

  late final LineAgeHistogramGeometry _geometry = LineAgeHistogramGeometry(
    size,
  );
  late final LineAgeMonthColumns _columns = _geometry.columnsFor(
    report.timelineMonths.length,
  );

  late final double _plotHeight = math.max(
    0.0,
    (size.height -
            LineAgeHistogramGeometry.topPad -
            LineAgeHistogramGeometry.paneTitleHeight * 2 -
            _monthNamesHeight -
            LineAgeHistogramGeometry.paneGap -
            LineAgeHistogramGeometry.bottomGutter) /
        2,
  );

  late final ProjectSizeSharePane projectSizeShares = ProjectSizeSharePane(
    report: report,
    geometry: _geometry,
    columns: _columns,
    emphasis: emphasis,
    legend: legend,
    plot: Rect.fromLTWH(
      LineAgeHistogramGeometry.leftGutter,
      LineAgeHistogramGeometry.topPad +
          LineAgeHistogramGeometry.paneTitleHeight,
      _geometry.innerWidth,
      _plotHeight,
    ),
    titleY: LineAgeHistogramGeometry.topPad,
  );

  late final LastTouchedSharePane lastTouchedShares = LastTouchedSharePane(
    report: report,
    geometry: _geometry,
    columns: _columns,
    emphasis: emphasis,
    legend: legend,
    plot: Rect.fromLTWH(
      LineAgeHistogramGeometry.leftGutter,
      _lastTouchedTitleY + LineAgeHistogramGeometry.paneTitleHeight,
      _geometry.innerWidth,
      _plotHeight,
    ),
    titleY: _lastTouchedTitleY,
  );

  double get _lastTouchedTitleY =>
      projectSizeShares.plot.bottom +
      _monthNamesHeight +
      LineAgeHistogramGeometry.paneGap;

  String? repoAt(Offset position) {
    if (report.timelineMonths.isEmpty) return null;
    return projectSizeShares.repoAt(position) ??
        lastTouchedShares.repoAt(position);
  }

  void paint(Canvas canvas) {
    if (report.timelineMonths.isEmpty) return;
    LineAgeSelectedMonthAndYears(
      report: report,
      panesTop: projectSizeShares.plot.top,
      panesBottom: lastTouchedShares.plot.bottom,
      columns: _columns,
      emphasis: emphasis,
    ).paint(canvas);
    projectSizeShares.paint(canvas);
    lastTouchedShares.paint(canvas);
  }
}

class _RepoSharesPainter(final _RepoShareLayout layout) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => layout.paint(canvas);

  @override
  bool shouldRepaint(covariant _RepoSharesPainter oldDelegate) =>
      oldDelegate.layout.report != layout.report ||
      oldDelegate.layout.legend != layout.legend ||
      oldDelegate.layout.emphasis.selectedMonth !=
          layout.emphasis.selectedMonth ||
      oldDelegate.layout.emphasis.emphasizedDirectory !=
          layout.emphasis.emphasizedDirectory ||
      oldDelegate.layout.size != layout.size;
}
