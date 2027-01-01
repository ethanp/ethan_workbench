import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// One line from a session to the train that carried it, or from a train to an
/// install it queued.
class const GanttThread({
  required final Offset from,
  required final Offset to,
  required final Color color,
  required final bool isLit,
});

/// Draws the threads as curves that leave and arrive upright, the lit ones on
/// top.
class const GanttThreadPainter({
  required final List<GanttThread> threads,

  /// While something is selected, the threads that are not of it step back.
  required final bool isSomethingSelected,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double restingAlpha = isSomethingSelected ? 0.14 : 0.45;
    for (final isLit in [false, true]) {
      for (final thread in threads.where((thread) => thread.isLit == isLit)) {
        final double bend = max(16, (thread.to.dy - thread.from.dy) * 0.6);
        canvas.drawPath(
          Path()
            ..moveTo(thread.from.dx, thread.from.dy)
            ..cubicTo(
              thread.from.dx,
              thread.from.dy + bend,
              thread.to.dx,
              thread.to.dy - bend,
              thread.to.dx,
              thread.to.dy,
            ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isLit ? 3 : 1.6
            ..color = thread.color.withValues(alpha: isLit ? 1 : restingAlpha),
        );
      }
    }
  }

  @override
  bool shouldRepaint(GanttThreadPainter oldDelegate) => true;
}
