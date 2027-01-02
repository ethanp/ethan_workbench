import 'package:material_ui/material_ui.dart';

/// A stretch of a [PartsBar].
class const BarStretch({
  required final double value,
  required final Color color,
});

/// A whole split into its parts, each as long as its share.
class const PartsBar({super.key, required final List<BarStretch> stretches})
    extends StatelessWidget {
  static const _height = 16.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _height,
    child: CustomPaint(painter: _PartsBarPainter(stretches)),
  );
}

class const _PartsBarPainter(final List<BarStretch> stretches)
    extends CustomPainter {
  static const _gap = 1.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)),
    );
    final double whole = stretches.fold(
      0,
      (sum, stretch) => sum + stretch.value,
    );
    if (whole <= 0) return;
    var left = 0.0;
    for (final stretch in stretches) {
      final double right = left + stretch.value / whole * size.width;
      if (right - left > _gap) {
        canvas.drawRect(
          Rect.fromLTRB(
            left,
            0,
            right < size.width ? right - _gap : right,
            size.height,
          ),
          Paint()..color = stretch.color.withValues(alpha: 0.75),
        );
      }
      left = right;
    }
  }

  @override
  bool shouldRepaint(_PartsBarPainter oldDelegate) =>
      !identical(oldDelegate.stretches, stretches);
}
