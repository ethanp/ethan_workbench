import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'factory_report.dart';
import 'trailing_three_hours_axis.dart';

/// One measured line of a [FactoryVitalChart].
class const VitalLine({
  required final Color color,

  /// Null where nothing was measured, which breaks the line.
  required final double? Function(MachineReading reading) measure,
});

/// A vital over the past 3 hours on a scale from zero, each line filled under.
class const FactoryVitalChart({
  super.key,
  required final List<MachineReading> readings,
  required final List<VitalLine> lines,
  required final double axisTop,

  /// What is written at heights up the left side.
  required final Map<double, String> heightLabels,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(child: CustomPaint(painter: _VitalPainter(this)));
  }
}

class _VitalPainter(final FactoryVitalChart chart) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      TrailingThreeHoursAxis.leftLabelsWidth,
      6,
      size.width - ELayout.spaceXs,
      size.height - TrailingThreeHoursAxis.timeLabelsHeight,
    );
    double yOf(double amount) =>
        plot.bottom - (amount / chart.axisTop).clamp(0.0, 1.0) * plot.height;
    final gridLine = Paint()
      ..color = EColors.border.withValues(alpha: 0.6)
      ..strokeWidth = 0.5;
    for (final MapEntry(key: height, value: words)
        in chart.heightLabels.entries) {
      canvas.drawLine(
        Offset(plot.left, yOf(height)),
        Offset(plot.right, yOf(height)),
        gridLine,
      );
      TrailingThreeHoursAxis.paintLabel(
        canvas,
        words,
        Offset(plot.left - 5, yOf(height)),
        anchor: Alignment.centerRight,
      );
    }
    if (chart.readings.isEmpty) return;
    final axis = TrailingThreeHoursAxis(
      plot: plot,
      end: chart.readings.last.at,
    );
    axis.paintHoursAndNow(canvas);
    for (final line in chart.lines) {
      for (final stretch in TrailingThreeHoursAxis.unbrokenStretches(
        chart.readings,
      )) {
        final List<Offset> points = [];
        for (final reading in stretch) {
          final double? amount = line.measure(reading);
          if (amount == null) {
            _paintFilledLine(canvas, plot, line.color, points);
            points.clear();
          } else {
            points.add(Offset(axis.xOf(reading.at), yOf(amount)));
          }
        }
        _paintFilledLine(canvas, plot, line.color, points);
      }
    }
  }

  void _paintFilledLine(
    Canvas canvas,
    Rect plot,
    Color color,
    List<Offset> points,
  ) {
    if (points.isEmpty) return;
    if (points.length == 1) {
      canvas.drawCircle(points.single, 2, Paint()..color = color);
      return;
    }
    final line = Path()..addPolygon(points, false);
    canvas.drawPath(
      Path.from(line)
        ..lineTo(points.last.dx, plot.bottom)
        ..lineTo(points.first.dx, plot.bottom)
        ..close(),
      Paint()..color = color.withValues(alpha: 0.13),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_VitalPainter oldDelegate) => oldDelegate.chart != chart;
}
