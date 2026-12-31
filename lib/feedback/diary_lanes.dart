import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'lane_diary.dart';
import 'session_activity_color.dart';
import 'session_progress.dart';

enum DiaryLane() {
  you,
  claude,
}

/// Puts [child] beside [lane] at the height of [at] on the time axis, [lead]
/// below the child's top.
class const DiaryEntry({
  super.key,
  required final DiaryLane lane,
  required final DateTime at,
  final double lead = 0,

  /// The number of the message the child shows, which starts its arrow.
  final int? messageNumber,
  required super.child,
}) extends ParentDataWidget<DiaryEntryParentData> {
  @override
  void applyParentData(RenderObject renderObject) {
    final parentData = renderObject.parentData! as DiaryEntryParentData;
    parentData
      ..lane = lane
      ..at = at
      ..lead = lead
      ..messageNumber = messageNumber;
    renderObject.parent!.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => DiaryLanes;
}

class DiaryEntryParentData extends ContainerBoxParentData<RenderBox> {
  late DiaryLane lane;
  late DateTime at;
  late double lead;
  int? messageNumber;
}

/// Time running down two lanes, the user's and Claude's: each message an arrow
/// from when it was sent to when Claude got it, so a long slant is a long wait.
///
/// Heights follow time only loosely: an hour must not be an hour of scrolling,
/// and nothing may overlap, so later times are pushed down by what stands
/// above them.
class const DiaryLanes({
  super.key,
  required final LaneDiary diary,
  required List<DiaryEntry> entries,
}) extends MultiChildRenderObjectWidget {
  this : super(children: entries);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDiaryLanes(diary, MediaQuery.textScalerOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderDiaryLanes)
      ..diary = diary
      ..textScaler = MediaQuery.textScalerOf(context);
  }
}

/// Where the lanes and the two columns of words stand in a given width.
class _LaneColumns(final double width) {
  /// Narrower, and there is no room for words on both sides of the lanes: all
  /// of them go to the right, and the lanes close up.
  static const _oneColumnBelow = 540.0;

  bool get isOneColumn => width < _oneColumnBelow;

  double get youLaneX => isOneColumn ? 10 : youWidth + 24;
  double get claudeLaneX =>
      isOneColumn ? 52 : youLaneX + min(110.0, width * 0.14);
  double get claudeTextX => claudeLaneX + (isOneColumn ? 16 : 22);
  double get youWidth =>
      isOneColumn ? width - claudeTextX : min(300.0, width * 0.36);
}

class _RenderDiaryLanes(var LaneDiary _diary, var TextScaler _textScaler)
    extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, DiaryEntryParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, DiaryEntryParentData> {
  static const _laneWidth = 14.0;
  static const _entryGap = 8.0;
  static const _pixelsPerMinute = 6.0;
  static const _shortestStep = 5.0;
  static const _longestStep = 64.0;

  /// The height each moment of the diary was given.
  final Map<DateTime, double> _heightOf = {};

  /// Where each message's arrow starts.
  final Map<int, double> _sentHeightOf = {};

  set diary(LaneDiary diary) {
    _diary = diary;
    markNeedsLayout();
  }

  set textScaler(TextScaler textScaler) {
    if (textScaler == _textScaler) return;
    _textScaler = textScaler;
    markNeedsLayout();
  }

  double get _headerHeight => _textScaler.scale(13) + 14;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! DiaryEntryParentData) {
      child.parentData = DiaryEntryParentData();
    }
  }

  @override
  void performLayout() {
    final columns = _LaneColumns(constraints.maxWidth);
    final Map<DateTime, List<RenderBox>> entriesAt = {};
    for (
      RenderBox? child = firstChild;
      child != null;
      child = childAfter(child)
    ) {
      final parentData = child.parentData! as DiaryEntryParentData;
      final bool isLeft =
          !columns.isOneColumn && parentData.lane == DiaryLane.you;
      child.layout(
        BoxConstraints(
          maxWidth: isLeft
              ? columns.youWidth
              : constraints.maxWidth - columns.claudeTextX,
        ),
        parentUsesSize: true,
      );
      entriesAt.putIfAbsent(parentData.at, () => []).add(child);
    }

    final List<DateTime> moments = {
      ...entriesAt.keys,
      for (final stretch in [..._diary.work, ..._diary.waits]) ...[
        stretch.start,
        stretch.end,
      ],
      for (final entry in _diary.messages) ...[
        entry.message.at,
        ?entry.message.pickedUpAt,
      ],
      _diary.end,
    }.toList()..sort();

    _heightOf.clear();
    _sentHeightOf.clear();
    final List<double> bottoms = [_headerHeight, _headerHeight];
    int columnOf(DiaryEntryParentData parentData) =>
        columns.isOneColumn ? 1 : parentData.lane.index;
    double height = _headerHeight;
    DateTime? previous;
    for (final moment in moments) {
      if (previous != null) {
        height +=
            (moment.difference(previous).inSeconds / 60 * _pixelsPerMinute)
                .clamp(_shortestStep, _longestStep);
      }
      previous = moment;
      final List<RenderBox> entries = entriesAt[moment] ?? const [];
      final Set<int> pushed = {};
      for (final child in entries) {
        final parentData = child.parentData! as DiaryEntryParentData;
        final int column = columnOf(parentData);
        if (!pushed.add(column)) continue;
        height = max(height, bottoms[column] + _entryGap + parentData.lead);
      }
      _heightOf[moment] = height;
      for (final child in entries) {
        final parentData = child.parentData! as DiaryEntryParentData;
        final int column = columnOf(parentData);
        final double top = max(
          height - parentData.lead,
          bottoms[column] + _entryGap,
        );
        final double left = column == 0
            ? columns.youWidth - child.size.width
            : columns.claudeTextX;
        parentData.offset = Offset(left, top);
        bottoms[column] = top + child.size.height;
        if (parentData.messageNumber case final int number) {
          _sentHeightOf[number] = top + parentData.lead;
        }
      }
    }
    size = constraints.constrain(
      Size(
        constraints.maxWidth,
        max(max(bottoms[0], bottoms[1]), height) + _entryGap,
      ),
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) {
    final Canvas canvas = context.canvas;
    final columns = _LaneColumns(size.width);
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    _paintLaneNames(canvas, columns);
    for (final stretch in _diary.work) {
      _paintStretch(canvas, stretch, columns.claudeLaneX);
    }
    for (final wait in _diary.waits) {
      _paintStretch(canvas, wait, columns.youLaneX);
      _paintArrow(
        canvas,
        from: Offset(
          columns.claudeLaneX - _laneWidth / 2,
          _heightOf[wait.start]!,
        ),
        to: Offset(columns.youLaneX + _laneWidth / 2, _heightOf[wait.start]!),
        color: SessionActivity.waiting.color,
      );
    }
    for (final entry in _diary.messages) {
      _paintMessageArrow(canvas, entry, columns);
    }
    canvas.restore();
    defaultPaint(context, offset);
  }

  void _paintLaneNames(Canvas canvas, _LaneColumns columns) {
    double afterPreviousName = 0;
    for (final (name, centerX) in [
      ('You', columns.youLaneX),
      ('Claude', columns.claudeLaneX),
    ]) {
      final painter = TextPainter(
        text: TextSpan(text: name, style: InboxText.rowTitle),
        textDirection: TextDirection.ltr,
        textScaler: _textScaler,
      )..layout();
      // Kept inside the panel where the lane hugs its edge, and clear of the
      // other name where the lanes are close.
      final double left = max(afterPreviousName, centerX - painter.width / 2);
      painter.paint(canvas, Offset(left, 0));
      afterPreviousName = left + painter.width + ELayout.spaceSm;
      painter.dispose();
    }
  }

  void _paintStretch(Canvas canvas, DiaryStretch stretch, double centerX) {
    final double top = _heightOf[stretch.start]!;
    canvas.drawRect(
      Rect.fromLTRB(
        centerX - _laneWidth / 2,
        top,
        centerX + _laneWidth / 2,
        max(_heightOf[stretch.end]! - 2, top + 2),
      ),
      Paint()..color = stretch.activity.color,
    );
  }

  /// A message no session has yet points at the present, in the color of
  /// something still to happen. One whose pick-up was never recorded gets no
  /// arrow.
  void _paintMessageArrow(
    Canvas canvas,
    DiaryMessage entry,
    _LaneColumns columns,
  ) {
    final DateTime? pickedUpAt = entry.message.pickedUpAt;
    final bool isWaiting = entry.message.isAwaitingPickUp;
    final Offset sent = Offset(columns.youLaneX, _sentHeightOf[entry.number]!);
    final Color color = isWaiting ? EColors.warning : EColors.textPrimary;
    canvas.drawCircle(sent, 3.5, Paint()..color = color);
    if (pickedUpAt == null && !isWaiting) return;
    final double arrival = _heightOf[pickedUpAt ?? _diary.end]!;
    final Offset got = Offset(columns.claudeLaneX - _laneWidth / 2, arrival);
    _paintArrow(canvas, from: sent, to: got, color: color);
    if (isWaiting) return;
    canvas.drawLine(
      got,
      Offset(columns.claudeLaneX + _laneWidth / 2 + 5, arrival),
      Paint()
        ..color = color
        ..strokeWidth = 2,
    );
  }

  void _paintArrow(
    Canvas canvas, {
    required Offset from,
    required Offset to,
    required Color color,
  }) {
    final Paint stroke = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    canvas.drawLine(from, to, stroke);
    final double direction = (to - from).direction;
    canvas.drawPath(
      Path()
        ..moveTo(to.dx, to.dy)
        ..relativeLineTo(-7 * cos(direction - 0.45), -7 * sin(direction - 0.45))
        ..moveTo(to.dx, to.dy)
        ..relativeLineTo(
          -7 * cos(direction + 0.45),
          -7 * sin(direction + 0.45),
        ),
      stroke,
    );
  }
}
