import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_timeline.dart';
import 'message_number.dart';

/// A timeline as one bar, each stretch as long as its share of the time, with
/// the user's messages pinned above it where they were sent.
class const TimeStrip({
  super.key,
  required final FeedbackTimeline timeline,
  required final ValueChanged<TimeStretch> onStretchSelected,
  required final ValueChanged<TimelineMessage> onMessageSelected,
}) extends StatelessWidget {
  static double get _pinWidth => ELayout.typeSize(18);

  Duration get _total => timeline.stretches.fold(
    Duration.zero,
    (sum, stretch) => sum + stretch.length,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (timeline.messages.isNotEmpty) ...[
          _pins(constraints.maxWidth),
          ELayout.vSpace.xs,
        ],
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (tap) =>
              _selectAt(tap.localPosition.dx, constraints.maxWidth),
          onHorizontalDragUpdate: (drag) =>
              _selectAt(drag.localPosition.dx, constraints.maxWidth),
          child: SizedBox(
            height: ELayout.typeSize(24),
            child: ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(5)),
              child: CustomPaint(
                painter: _StretchesPainter(timeline.stretches, _total),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  void _selectAt(double x, double width) {
    var passed = Duration.zero;
    for (final stretch in timeline.stretches) {
      passed += stretch.length;
      if (x / width * _total.inMicroseconds <= passed.inMicroseconds) {
        return onStretchSelected(stretch);
      }
    }
    onStretchSelected(timeline.stretches.last);
  }

  /// How far along the bar [moment] is, from 0 to 1.
  double _shareAt(DateTime moment) {
    var passed = Duration.zero;
    for (final stretch in timeline.stretches) {
      if (moment.isBefore(stretch.start)) break;
      if (moment.isBefore(stretch.end)) {
        passed += moment.difference(stretch.start);
        break;
      }
      passed += stretch.length;
    }
    return passed.inMicroseconds / _total.inMicroseconds;
  }

  /// Messages sent close together stand side by side, not on each other.
  Widget _pins(double width) {
    final List<double> lefts = [];
    for (final entry in timeline.messages) {
      final double wanted = _shareAt(entry.message.at) * width - _pinWidth / 2;
      lefts.add(max(wanted, lefts.isEmpty ? 0 : lefts.last + _pinWidth));
    }
    var rightLimit = width - _pinWidth;
    for (var index = lefts.length - 1; index >= 0; index--) {
      lefts[index] = max(0, min(lefts[index], rightLimit));
      rightLimit = lefts[index] - _pinWidth;
    }
    return SizedBox(
      height: _pinWidth,
      child: Stack(
        children: [
          for (final (index, entry) in timeline.messages.indexed)
            Positioned(
              left: lefts[index],
              width: _pinWidth,
              top: 0,
              bottom: 0,
              child: InkWell(
                key: ValueKey(('pin', entry.number)),
                onTap: () => onMessageSelected(entry),
                child: Center(
                  child: MessageNumber(
                    number: entry.number,
                    isAwaitingPickUp: entry.message.isAwaitingPickUp,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class const _StretchesPainter(
  final List<TimeStretch> stretches,
  final Duration total,
) extends CustomPainter {
  static const _gap = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    var left = 0.0;
    for (final stretch in stretches) {
      final double width =
          size.width * stretch.length.inMicroseconds / total.inMicroseconds;
      // A sliver narrower than the gap still shows, as itself.
      canvas.drawRect(
        Rect.fromLTWH(left, 0, max(width - _gap, min(width, 1)), size.height),
        Paint()..color = stretch.use.color,
      );
      left += width;
    }
  }

  @override
  bool shouldRepaint(_StretchesPainter oldDelegate) => true;
}
