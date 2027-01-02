import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../factory_style.dart';
import '../factory_timeline.dart';
import 'bay_time_buckets.dart';
import 'bay_time_range.dart';

enum _RailGrab() {
  newerHandle,
  olderHandle,
  window,
}

/// A miniature of the bays down the side, now at the top, with a window over
/// what the chart shows. Drag either handle to change how much that is, or the
/// window to slide it.
class const TimeRail({
  super.key,
  required final FactoryTimeline timeline,

  /// What the rail covers. It has to hold still during a drag.
  required final BayTimeRange span,
  required final BayTimeRange shown,
  required final int bayLimit,
  required final Color Function(String app) tintOf,
  required final VoidCallback onDragStarted,
  required final ValueChanged<BayTimeRange> onRangeDragged,
  required final VoidCallback onDragEnded,
}) extends StatefulWidget {
  static const width = 46.0;

  @override
  State<TimeRail> createState() => _TimeRailState();
}

class _TimeRailState() extends State<TimeRail> {
  /// How far into the window a handle can be grabbed, so that a small window
  /// can still be slid by its middle.
  static const _handleReach = 30.0;

  _RailGrab? _grab;
  late BayTimeRange _shownAtGrab;
  late double _yAtGrab;

  double get _height => context.size!.height;

  double _y(DateTime time) =>
      _height *
      widget.span.to.difference(time).inMilliseconds /
      widget.span.length.inMilliseconds;

  void _beginDrag(DragStartDetails details) {
    final double y = details.localPosition.dy;
    final double top = _y(widget.shown.to);
    final double bottom = _y(widget.shown.from);
    final double reach = min(_handleReach, (bottom - top) / 3);
    _shownAtGrab = widget.shown;
    _yAtGrab = y;
    _grab = y < top + reach
        ? _RailGrab.newerHandle
        : y > bottom - reach
        ? _RailGrab.olderHandle
        : _RailGrab.window;
    widget.onDragStarted();
  }

  void _drag(DragUpdateDetails details) {
    // Moved by as much as the finger, so that grabbing beside a handle does
    // not make it jump.
    final Duration older =
        widget.span.length *
        ((details.localPosition.dy - _yAtGrab) / max(1, _height));
    final BayTimeRange limits = widget.span;
    widget.onRangeDragged(switch (_grab!) {
      _RailGrab.newerHandle => _shownAtGrab.endingAt(
        _shownAtGrab.to.subtract(older),
        limits: limits,
      ),
      _RailGrab.olderHandle => _shownAtGrab.startingAt(
        _shownAtGrab.from.subtract(older),
        limits: limits,
      ),
      _RailGrab.window => _shownAtGrab.shifted(-older, limits: limits),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Time shown: ${widget.shown.caption(now: widget.timeline.now)}',
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeUpDown,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onVerticalDragStart: _beginDrag,
          onVerticalDragUpdate: _drag,
          onVerticalDragEnd: (_) => widget.onDragEnded(),
          onVerticalDragCancel: widget.onDragEnded,
          child: SizedBox(
            width: TimeRail.width,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Apart, so that a drag does not paint the bays again.
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _BusyBaysDownTheRail(
                      timeline: widget.timeline,
                      span: widget.span,
                      bayLimit: widget.bayLimit,
                      tintOf: widget.tintOf,
                    ),
                  ),
                ),
                CustomPaint(
                  painter: _ShownWindow(span: widget.span, shown: widget.shown),
                ),
                // Over the shade, so that they read outside the window too.
                CustomPaint(
                  painter: _DatesDownTheRail(
                    span: widget.span,
                    textScaler: MediaQuery.textScalerOf(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BusyBaysDownTheRail({
  required final FactoryTimeline timeline,
  required final BayTimeRange span,
  required final int bayLimit,
  required final Color Function(String app) tintOf,
}) extends CustomPainter {
  static const _rowHeight = 8.0;
  static const _corner = Radius.circular(8);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, _corner));
    canvas.drawRect(Offset.zero & size, Paint()..color = EColors.surfaceInset);
    final int rows = max(1, size.height ~/ _rowHeight);
    final Duration rowLength = span.length ~/ rows;
    final List<BayTimeRange> stretches = [
      for (int row = 0; row < rows; row++)
        BayTimeRange(
          from: span.from.add(rowLength * row),
          to: span.from.add(rowLength * (row + 1)),
        ),
    ];
    final busy = BusyTime.of(
      timeline.bays.expand((sessions) => sessions),
      stretches,
    );
    final double tall = size.height / rows;
    for (int row = 0; row < rows; row++) {
      double left = 0;
      for (final MapEntry(key: app, value: length) in busy.byAppIn(row)) {
        final double wide =
            size.width *
            length.inMilliseconds /
            max(1, rowLength.inMilliseconds * bayLimit);
        canvas.drawRect(
          Rect.fromLTWH(
            left,
            size.height - (row + 1) * tall + 0.5,
            wide,
            tall - 1,
          ),
          Paint()..color = tintOf(app).withValues(alpha: 0.8),
        );
        left += wide;
      }
    }
  }

  @override
  bool shouldRepaint(_BusyBaysDownTheRail oldDelegate) =>
      oldDelegate.timeline != timeline ||
      oldDelegate.span != span ||
      oldDelegate.tintOf != tintOf;
}

class _ShownWindow({
  required final BayTimeRange span,
  required final BayTimeRange shown,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    double y(DateTime time) =>
        (size.height *
                span.to.difference(time).inMilliseconds /
                span.length.inMilliseconds)
            .clamp(0, size.height);
    final double top = y(shown.to);
    final double bottom = y(shown.from);
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
    );
    final shade = Paint()..color = EColors.surfaceInset.withValues(alpha: 0.6);
    canvas.drawRect(Rect.fromLTRB(0, 0, size.width, top), shade);
    canvas.drawRect(Rect.fromLTRB(0, bottom, size.width, size.height), shade);
    final window = Rect.fromLTRB(0, top, size.width, bottom);
    canvas.drawRect(
      window,
      Paint()..color = EColors.accentGlow.withValues(alpha: 0.18),
    );
    canvas.drawRect(
      window.deflate(0.5),
      Paint()
        ..color = EColors.accentGlow.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke,
    );
    for (final edge in [top, bottom]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(size.width / 2, edge.clamp(3, size.height - 3)),
            width: size.width - 10,
            height: 5,
          ),
          const Radius.circular(3),
        ),
        Paint()..color = EColors.textPrimary,
      );
    }
  }

  @override
  bool shouldRepaint(_ShownWindow oldDelegate) =>
      oldDelegate.span != span || oldDelegate.shown != shown;
}

/// A line where each day, week or month begins, named on its own side.
class _DatesDownTheRail({
  required final BayTimeRange span,
  required final TextScaler textScaler,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final int days = span.length.inDays;
    final DateTime first = span.from.toLocal();
    final (DateFormat format, DateTime Function(int index) dateAt) = days < 8
        ? (
            DateFormat('EEE'),
            (index) => DateTime(first.year, first.month, first.day + index),
          )
        : days < 90
        ? (
            DateFormat('MMM d'),
            (index) => DateTime(
              first.year,
              first.month,
              first.day - first.weekday + 1 + index * DateTime.daysPerWeek,
            ),
          )
        : (
            DateFormat('MMM'),
            (index) => DateTime(first.year, first.month + index),
          );
    double lastNameTop = double.infinity;
    for (int index = 0; dateAt(index).isBefore(span.to); index++) {
      final DateTime date = dateAt(index);
      if (date.isBefore(span.from)) continue;
      final double y =
          size.height *
          span.to.difference(date).inMilliseconds /
          span.length.inMilliseconds;
      final name = TextPainter(
        text: TextSpan(
          text: format.format(date),
          style: FactoryText.changeTitle.copyWith(
            fontSize: 10,
            shadows: const [Shadow(color: EColors.surfaceInset, blurRadius: 3)],
          ),
        ),
        textDirection: .ltr,
        textScaler: textScaler,
      )..layout();
      final double nameTop = y - name.height - 1;
      if (nameTop < 2 || nameTop + name.height > lastNameTop) continue;
      canvas.drawRect(
        Rect.fromLTWH(0, y, size.width, 1),
        Paint()..color = const Color(0x55FFFFFF),
      );
      name.paint(canvas, Offset(5, nameTop));
      lastNameTop = nameTop;
    }
  }

  @override
  bool shouldRepaint(_DatesDownTheRail oldDelegate) =>
      oldDelegate.span != span || oldDelegate.textScaler != textScaler;
}
