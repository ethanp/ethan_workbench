import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'campaign_style.dart';

/// How a line of a diagram ends.
enum UmlLineEnd() {
  openArrow,
  filledArrow,
  hollowTriangle,
  filledDiamond,
}

/// What both kinds of diagram are drawn with.
abstract final class UmlDrawing() {
  static const line = EColors.textMuted;
  static const boxFill = EColors.surfaceRaised;
  static const boxBorder = EColors.borderStrong;
  static const surface = EColors.surfaceInset;
  static const boxRadius = Radius.circular(6);

  static TextStyle get label =>
      CampaignText.note.copyWith(fontSize: 10.5, height: 1.2);

  static TextPainter laidOut(
    String text,
    TextStyle style, {
    required TextScaler textScaler,
    double maxWidth = double.infinity,
    TextAlign textAlign = TextAlign.start,
  }) => TextPainter(
    text: TextSpan(text: text, style: style),
    textAlign: textAlign,
    textScaler: textScaler,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: maxWidth);

  static void paintLine(
    Canvas canvas,
    List<Offset> route, {
    required bool isDashed,
  }) {
    final paint = Paint()
      ..color = line
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (var index = 1; index < route.length; index++) {
      final Offset from = route[index - 1];
      final Offset to = route[index];
      if (!isDashed) {
        canvas.drawLine(from, to, paint);
        continue;
      }
      final double length = (to - from).distance;
      for (double at = 0; at < length; at += 7) {
        canvas.drawLine(
          Offset.lerp(from, to, at / length)!,
          Offset.lerp(from, to, math.min(at + 4, length) / length)!,
          paint,
        );
      }
    }
  }

  /// At [tip], pointing away from [from].
  static void paintEnd(
    Canvas canvas,
    UmlLineEnd end, {
    required Offset tip,
    required Offset from,
  }) {
    final Offset back = (from - tip) / (from - tip).distance;
    final side = Offset(-back.dy, back.dx);
    Offset at(double along, double across) =>
        tip + back * along + side * across;
    final path = Path()..moveTo(at(7, 4).dx, at(7, 4).dy);
    path.lineTo(tip.dx, tip.dy);
    path.lineTo(at(7, -4).dx, at(7, -4).dy);
    if (end == UmlLineEnd.filledDiamond) {
      path.lineTo(at(14, 0).dx, at(14, 0).dy);
    }
    if (end != UmlLineEnd.openArrow) path.close();
    if (end != UmlLineEnd.openArrow) {
      canvas.drawPath(
        path,
        Paint()..color = end == UmlLineEnd.hollowTriangle ? surface : line,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  /// [label] with what lies behind it cleared.
  static void paintLabel(Canvas canvas, TextPainter label, Offset topLeft) {
    canvas.drawRect(
      (topLeft & label.size).inflate(2),
      Paint()..color = surface,
    );
    label.paint(canvas, topLeft);
  }

  static void paintBox(Canvas canvas, Rect rect) {
    final box = RRect.fromRectAndRadius(rect, boxRadius);
    canvas.drawRRect(box, Paint()..color = boxFill);
    canvas.drawRRect(
      box,
      Paint()
        ..color = boxBorder
        ..style = PaintingStyle.stroke,
    );
  }
}
