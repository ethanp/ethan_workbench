import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/painting.dart';

import '../ui/workbench_action_accents.dart';
import 'line_age_histogram_emphasis.dart';
import 'line_age_histogram_geometry.dart';
import 'line_age_report.dart';

/// Selected-month column through a chart's panes, and years under its
/// bottom pane.
class const LineAgeSelectedMonthAndYears({
  required final LineAgeReport report,

  /// Top of the first pane's plot.
  required final double panesTop,

  /// Bottom of the last pane's plot; years hang below it.
  required final double panesBottom,
  required final LineAgeMonthColumns columns,
  required final LineAgeHistogramEmphasis emphasis,
}) {
  void paint(Canvas canvas) {
    _paintSelectedMonthThroughPanes(canvas);
    _paintYearBoundariesThroughPanes(canvas);
    _paintYearsUnderBottomPane(canvas);
  }

  void _paintSelectedMonthThroughPanes(Canvas canvas) {
    for (
      var monthIndex = 0;
      monthIndex < report.timelineMonths.length;
      monthIndex++
    ) {
      final month = report.timelineMonths[monthIndex];
      final isSelected = emphasis.isSelected(month.month);
      final isHovered = emphasis.isHovered(month.month);
      if (!isSelected && !isHovered) continue;
      final x = columns.leftAt(monthIndex);
      canvas.drawRect(
        Rect.fromLTRB(x, panesTop, x + columns.width, panesBottom),
        Paint()
          ..color = WorkbenchActionAccents.lineAge.withValues(
            alpha: isSelected ? 0.12 : 0.06,
          ),
      );
    }
  }

  void _paintYearBoundariesThroughPanes(Canvas canvas) {
    final bands = report.yearBands;
    if (bands.length < 2) return;
    final paint = Paint()
      ..color = EColors.borderStrong.withValues(alpha: 0.42)
      ..strokeWidth = 1;
    for (var bandIndex = 1; bandIndex < bands.length; bandIndex++) {
      final previous = bands[bandIndex - 1];
      final next = bands[bandIndex];
      final x =
          (columns.rightAt(previous.lastMonthIndex) +
              columns.leftAt(next.firstMonthIndex)) /
          2;
      canvas.drawLine(Offset(x, panesTop), Offset(x, panesBottom + 34), paint);
    }
  }

  void _paintYearsUnderBottomPane(Canvas canvas) {
    for (final band in report.yearBands) {
      final left = columns.leftAt(band.firstMonthIndex);
      final right = columns.rightAt(band.lastMonthIndex);
      final label = TextPainter(
        text: TextSpan(
          text: '${band.year}',
          style: const TextStyle(
            color: EColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        Offset((left + right) / 2 - label.width / 2, panesBottom + 38),
      );
    }
  }
}
