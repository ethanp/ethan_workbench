import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// Project size at month-end as a filled line, without axes or labels. Takes
/// at least two [sizes], oldest first.
class AreaThroughMonthEnds({
  required final List<int> sizes,
  required final Color color,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final int peak = math.max(1, sizes.reduce(math.max));
    final points = [
      for (final (index, lineCount) in sizes.indexed)
        Offset(
          size.width * index / (sizes.length - 1),
          // A little headroom, so the peak's stroke is not cut off.
          size.height - (size.height - 2) * lineCount / peak,
        ),
    ];
    final line = Path()..addPolygon(points, false);
    canvas.drawPath(
      Path.from(line)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = color.withValues(alpha: 0.18),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(AreaThroughMonthEnds oldDelegate) =>
      !listEquals(oldDelegate.sizes, sizes) || oldDelegate.color != color;
}

/// One bar per month of [lineCounts], oldest first. A month with no lines
/// keeps a stub, so the months stay countable.
class LastTouchedMonthSparkbars({
  required final List<int> lineCounts,
  required final Color color,
}) extends CustomPainter {
  static const _gap = 3.0;
  static const _emptyHeight = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final int peak = math.max(1, lineCounts.reduce(math.max));
    final double width =
        (size.width - _gap * (lineCounts.length - 1)) / lineCounts.length;
    for (final (index, lineCount) in lineCounts.indexed) {
      final double height = math.max(
        _emptyHeight,
        size.height * lineCount / peak,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            index * (width + _gap),
            size.height - height,
            width,
            height,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = color.withValues(alpha: lineCount == 0 ? 0.3 : 1),
      );
    }
  }

  @override
  bool shouldRepaint(LastTouchedMonthSparkbars oldDelegate) =>
      !listEquals(oldDelegate.lineCounts, lineCounts) ||
      oldDelegate.color != color;
}
