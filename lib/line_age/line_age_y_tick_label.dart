import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/painting.dart';

/// Left-axis tick label: a compact count (`2.5k`) or a share (`75%`).
class LineAgeYTickLabel._(final TextPainter _painter) {
  factory count(num value) =>
      LineAgeYTickLabel._text(value.round().asCompactCount);

  /// [fraction] of 1, shown as a whole percent.
  factory percent(double fraction) =>
      LineAgeYTickLabel._text('${(fraction * 100).round()}%');

  factory _text(String text) {
    return LineAgeYTickLabel._(
      TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            color: EColors.textMuted,
            fontSize: 11,
          ).inChartFont,
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
  }

  double get width => _painter.width;

  double get height => _painter.height;

  void paint(Canvas canvas, Offset offset) => _painter.paint(canvas, offset);
}
