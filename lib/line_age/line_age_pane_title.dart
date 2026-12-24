import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/painting.dart';

/// Shared pane heading for project size and last-touched. Always one line:
/// the plot starts right under it.
class LineAgePaneTitle(final String text) {
  late final TextPainter _painter = TextPainter(
    text: TextSpan(text: text, style: EText.sectionTitle),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '\u2026',
  )..layout();

  double get width => _painter.width;

  void paint(Canvas canvas, Offset offset, {required double maxWidth}) {
    _painter.layout(maxWidth: maxWidth);
    _painter.paint(canvas, offset);
  }
}
