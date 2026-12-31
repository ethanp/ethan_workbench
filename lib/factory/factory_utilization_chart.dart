import 'dart:math';

import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import 'factory_report.dart';
import 'factory_style.dart';

/// Utilization over the past 3 hours, as a lightly smoothed line over its zones
/// in faint bands, with the average and the line's peak marked.
class const FactoryUtilizationChart({
  super.key,
  required final FactoryReport report,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: CustomPaint(painter: _UtilizationPainter(report)),
    );
  }
}

class _UtilizationPainter(final FactoryReport report) extends CustomPainter {
  static const _window = Duration(hours: 3);

  /// Readings come each minute. A longer silence, such as the Mac asleep, is
  /// left as a break in the line.
  static const _longestBridgedGap = Duration(minutes: 3);
  static const _smoother = CenteredMovingAverage(halfWindow: 2, passCount: 2);
  static const _percentAxisWidth = 28.0;
  static const _timeAxisHeight = 18.0;
  static const _labelSize = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      _percentAxisWidth,
      EChartAverageAndPeakMarks.heightAbovePlot,
      size.width - ELayout.spaceXs,
      size.height - _timeAxisHeight,
    );
    final List<LoadReading> readings = report.loadHistory;
    // Each unbroken stretch is smoothed alone, so nothing is averaged across a
    // silence.
    final List<List<double>> smoothedStretches = readings
        .splitBetween(
          (earlier, later) =>
              later.at.difference(earlier.at) > _longestBridgedGap,
        )
        .map(
          (stretch) => _smoother.smoothValues(
            stretch.mapL((reading) => reading.load * 100 / report.coreCount),
          ),
        )
        .toList();
    final List<double> percents = smoothedStretches.flattenedToList;
    // Room for the overloaded band even on a quiet day, and more when a peak
    // goes past it.
    final double top = max(300, percents.isEmpty ? 0 : percents.max)
        .toDouble();
    final double axisTop = (top / 100).ceil() * 100;
    double yOf(double percent) =>
        plot.bottom - percent / axisTop * plot.height;

    _paintZonesAsFaintBands(canvas, plot, yOf, axisTop);
    if (readings.isEmpty) return;
    final DateTime end = readings.last.at;
    final DateTime start = end.subtract(_window);
    double xOf(DateTime at) =>
        plot.left +
        at.difference(start).inMilliseconds /
            _window.inMilliseconds *
            plot.width;
    _paintHoursAndNow(canvas, plot, start, end, xOf);

    final List<Offset> points = [
      for (final (index, reading) in readings.indexed)
        Offset(xOf(reading.at), yOf(percents[index])),
    ];
    _strokeLineBrokenAtGaps(canvas, smoothedStretches, points);
    if (points.length > 1) {
      final double average =
          readings.map((reading) => reading.load).average *
          100 /
          report.coreCount;
      final double peak = percents.max;
      EChartAverageAndPeakMarks(
        plotArea: plot,
        line: points,
        peak: points[percents.indexOf(peak)],
        peakCaption: 'peak ${peak.round()}%',
        averageY: yOf(average),
        averageCaption: 'avg ${average.round()}%',
        color: EColors.textPrimary,
      ).paint(canvas);
    }
    canvas.drawCircle(
      points.last,
      3.5,
      Paint()..color = EColors.textPrimary,
    );
  }

  void _paintZonesAsFaintBands(
    Canvas canvas,
    Rect plot,
    double Function(double percent) yOf,
    double axisTop,
  ) {
    for (final zone in UtilizationZone.values) {
      final double upper = zone == UtilizationZone.values.last
          ? axisTop
          : UtilizationZone.values[zone.index + 1].abovePercent.toDouble();
      final band = Rect.fromLTRB(
        plot.left,
        yOf(upper),
        plot.right,
        yOf(zone.abovePercent.toDouble()),
      );
      canvas.drawRect(
        band,
        Paint()..color = zone.color.withValues(alpha: 0.11),
      );
      _paintLabel(
        canvas,
        zone.name,
        band.topLeft + const Offset(5, 3),
        color: zone.color.withValues(alpha: 0.8),
      );
    }
    final gridLine = Paint()
      ..color = EColors.border.withValues(alpha: 0.6)
      ..strokeWidth = 0.5;
    for (var percent = 0; percent <= axisTop; percent += 100) {
      final double y = yOf(percent.toDouble());
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridLine);
      _paintLabel(
        canvas,
        '$percent',
        Offset(plot.left - 5, y),
        anchor: Alignment.centerRight,
      );
    }
  }

  void _paintHoursAndNow(
    Canvas canvas,
    Rect plot,
    DateTime start,
    DateTime end,
    double Function(DateTime at) xOf,
  ) {
    final double y = plot.bottom + 4;
    _paintLabel(
      canvas,
      'now',
      Offset(plot.right, y),
      anchor: Alignment.topRight,
      color: EColors.danger,
    );
    for (
      var hour = DateTime(start.year, start.month, start.day, start.hour + 1);
      !hour.isAfter(end);
      hour = hour.add(const Duration(hours: 1))
    ) {
      final double x = xOf(hour);
      // Too near the right edge to share the line with "now".
      if (plot.right - x < 46) continue;
      _paintLabel(
        canvas,
        DateFormat('h a').format(hour),
        Offset(max(x, plot.left + 14), y),
        anchor: Alignment.topCenter,
      );
    }
  }

  void _strokeLineBrokenAtGaps(
    Canvas canvas,
    List<List<double>> stretches,
    List<Offset> points,
  ) {
    final line = Path();
    var firstPointIndex = 0;
    for (final stretch in stretches) {
      line.addPolygon(
        points.sublist(firstPointIndex, firstPointIndex + stretch.length),
        false,
      );
      firstPointIndex += stretch.length;
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = EColors.textPrimary
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  /// [anchor] is the point of the label that lands on [at].
  void _paintLabel(
    Canvas canvas,
    String words,
    Offset at, {
    Alignment anchor = Alignment.topLeft,
    Color color = EColors.textMuted,
  }) {
    final label = TextPainter(
      text: TextSpan(
        text: words,
        style: TextStyle(color: color, fontSize: _labelSize).inChartFont,
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, at - anchor.alongSize(label.size));
  }

  @override
  bool shouldRepaint(_UtilizationPainter oldDelegate) =>
      oldDelegate.report != report;
}
