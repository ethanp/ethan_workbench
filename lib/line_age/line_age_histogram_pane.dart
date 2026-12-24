import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/painting.dart';

import 'line_age_histogram_emphasis.dart';
import 'line_age_histogram_geometry.dart';
import 'line_age_pane_title.dart';
import 'line_age_report.dart';
import 'line_age_y_tick_label.dart';

/// Shared pane marks: title, nice-Y rules, zero, y tick labels, month names.
abstract class const LineAgeHistogramPane({
  required final LineAgeReport report,
  required final LineAgeHistogramGeometry geometry,
  required final LineAgeMonthColumns columns,
  required final EChartValueScale scale,
  required final LineAgeHistogramEmphasis emphasis,
}) {
  static const _yTickLabelGap = 8.0;

  Rect get plot;
  double get titleY;
  String get title;

  /// Whether the month carries its name and value. The latest month does,
  /// then every [LineAgeMonthColumns.monthsPerLabel] before it. The selected
  /// or hovered month always does, and silences any label it would overlap.
  bool labelsMonth(int monthIndex) {
    final List<LineAgeMonth> months = report.timelineMonths;
    bool isPicked(LineAgeMonth month) =>
        emphasis.isSelected(month.month) || emphasis.isHovered(month.month);
    if (isPicked(months[monthIndex])) return true;
    final int stride = columns.monthsPerLabel;
    if ((months.length - 1 - monthIndex) % stride != 0) return false;
    return !months
        .sublist(
          math.max(0, monthIndex - stride + 1),
          math.min(months.length, monthIndex + stride),
        )
        .any(isPicked);
  }

  void paint(Canvas canvas) {
    _paintPaneTitle(canvas);
    paintBesidePaneTitle(canvas);
    _paintNiceYRules(canvas);
    _paintZeroBaseline(canvas);
    _paintYTickLabels(canvas);
    _paintRotatedMonthNames(canvas);
    paintAlongMonths(canvas);
  }

  void paintBesidePaneTitle(Canvas canvas) {}

  void paintAlongMonths(Canvas canvas);

  LineAgeYTickLabel yTickLabel(double tick) => LineAgeYTickLabel.count(tick);

  void _paintPaneTitle(Canvas canvas) {
    LineAgePaneTitle(title).paint(
      canvas,
      Offset(geometry.margin.left, titleY),
      maxWidth: geometry.innerWidth,
    );
  }

  void _paintNiceYRules(Canvas canvas) {
    if (scale.max <= 0) return;
    final paint = Paint()
      ..color = EColors.border.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (final tick in scale.ticks) {
      if (tick == 0) continue;
      final y = geometry.yInPlot(plot, tick, scale.max);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), paint);
    }
  }

  void _paintZeroBaseline(Canvas canvas) {
    canvas.drawLine(
      plot.bottomLeft,
      plot.bottomRight,
      Paint()
        ..color = EColors.borderStrong.withValues(alpha: 0.7)
        ..strokeWidth = 1,
    );
  }

  void _paintYTickLabels(Canvas canvas) {
    if (scale.max <= 0) return;
    for (final tick in scale.ticks) {
      final LineAgeYTickLabel label = yTickLabel(tick);
      final labelTop =
          geometry.yInPlot(plot, tick, scale.max) - label.height / 2;
      label.paint(
        canvas,
        Offset(plot.left - label.width - _yTickLabelGap, labelTop),
      );
      label.paint(canvas, Offset(plot.right + _yTickLabelGap, labelTop));
    }
  }

  void _paintRotatedMonthNames(Canvas canvas) {
    for (
      var monthIndex = 0;
      monthIndex < report.timelineMonths.length;
      monthIndex++
    ) {
      if (!labelsMonth(monthIndex)) continue;
      final month = report.timelineMonths[monthIndex];
      final selected = emphasis.isSelected(month.month);
      final hovered = emphasis.isHovered(month.month);
      final label = TextPainter(
        text: TextSpan(
          text: month.shortMonthNameOmittingCurrentYear,
          style: TextStyle(
            color: selected || hovered
                ? EColors.textPrimary
                : month.isEmpty
                ? EColors.textMuted.withValues(alpha: 0.55)
                : EColors.textMuted,
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ).inChartFont,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(columns.centerAt(monthIndex), plot.bottom + 8);
      canvas.rotate(-0.65);
      label.paint(canvas, Offset(-label.width / 2, 0));
      canvas.restore();
    }
  }
}
