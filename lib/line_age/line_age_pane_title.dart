import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/painting.dart';

/// Shared pane heading for project size and last-touched.
class LineAgePaneTitle(final String text) {
  void paint(Canvas canvas, Offset offset, {required double maxWidth}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: EText.sectionTitle),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }
}
