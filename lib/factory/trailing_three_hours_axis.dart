import 'dart:math';

import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import 'factory_report.dart';

/// The time axis the Factory's charts share: the 3 hours up to [end] across
/// [plot], with its hours and "now" under it.
class const TrailingThreeHoursAxis({
  required final Rect plot,
  required final DateTime end,
}) {
  static const _window = Duration(hours: 3);

  /// Readings come each minute. A longer silence, such as the Mac asleep, is
  /// left as a break in the line.
  static const _longestBridgedGap = Duration(minutes: 3);

  static const leftLabelsWidth = 28.0;
  static const timeLabelsHeight = 18.0;

  /// [readings] cut wherever nothing was recorded for a while.
  static Iterable<List<MachineReading>> unbrokenStretches(
    List<MachineReading> readings,
  ) => readings.splitBetween(
    (earlier, later) => later.at.difference(earlier.at) > _longestBridgedGap,
  );

  double xOf(DateTime at) =>
      plot.left +
      at.difference(end.subtract(_window)).inMilliseconds /
          _window.inMilliseconds *
          plot.width;

  void paintHoursAndNow(Canvas canvas) {
    final DateTime start = end.subtract(_window);
    final double y = plot.bottom + 4;
    paintLabel(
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
      paintLabel(
        canvas,
        DateFormat('h a').format(hour),
        Offset(max(x, plot.left + 14), y),
        anchor: Alignment.topCenter,
      );
    }
  }

  /// [anchor] is the point of the label that lands on [at].
  static void paintLabel(
    Canvas canvas,
    String words,
    Offset at, {
    Alignment anchor = Alignment.topLeft,
    Color color = EColors.textMuted,
  }) {
    final label = TextPainter(
      text: TextSpan(
        text: words,
        style: TextStyle(color: color, fontSize: 10).inChartFont,
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, at - anchor.alongSize(label.size));
  }
}
