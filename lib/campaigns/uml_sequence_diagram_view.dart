import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/uml_diagram.dart';
import 'campaign_style.dart';
import 'uml_drawing.dart';

/// Who takes part, side by side, and what they send one another, downwards.
class const UmlSequenceDiagramView({
  super.key,
  required final UmlSequenceDiagram diagram,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final drawing = _SequenceDrawing(
        diagram,
        width: constraints.maxWidth,
        textScaler: MediaQuery.textScalerOf(context),
      );
      return CustomPaint(
        size: Size(constraints.maxWidth, drawing.height),
        painter: _SequencePainter(drawing),
      );
    },
  );
}

class _SequenceDrawing(
  final UmlSequenceDiagram _diagram, {
  required final double width,
  required final TextScaler _textScaler,
}) {
  static const _betweenNames = 8.0;
  static const _nameInset = 7.0;
  static const _labelToLine = 3.0;
  static const _afterMessage = 12.0;

  /// How far a message to oneself goes out and comes down.
  static const _loop = Size(16, 12);

  late final double _column = width / _diagram.participants.length;
  late final List<TextPainter> _names = [
    for (final participant in _diagram.participants)
      UmlDrawing.laidOut(
        participant,
        CampaignText.name.copyWith(fontSize: 11.5, height: 1.2),
        textScaler: _textScaler,
        maxWidth: _column - _betweenNames - 2 * _nameInset,
        textAlign: TextAlign.center,
      ),
  ];
  late final double _headHeight = _names.map((name) => name.height).max + 2 * 6;
  late final List<TextPainter> _labels = [
    for (final message in _diagram.messages)
      UmlDrawing.laidOut(
        message.label,
        CampaignText.code.copyWith(height: 1.25),
        textScaler: _textScaler,
        // A label may reach past a short arrow, as its row is its own.
        maxWidth: math.min(width, math.max(_span(message) * _column - 12, 150)),
        textAlign: TextAlign.center,
      ),
  ];

  late final double height =
      _headHeight + 12 + _diagram.messages.indexed.map(_rowHeight).sum;

  double _rowHeight((int, UmlMessage) indexed) =>
      _labels[indexed.$1].height +
      _labelToLine +
      (_span(indexed.$2) == 0 ? _loop.height : 0) +
      _afterMessage;

  double _xOf(String participant) =>
      _column * (_diagram.participants.indexOf(participant) + .5);

  int _span(UmlMessage message) =>
      (_diagram.participants.indexOf(message.from) -
              _diagram.participants.indexOf(message.to))
          .abs();

  void paint(Canvas canvas) {
    for (final (int index, String participant)
        in _diagram.participants.indexed) {
      final double x = _xOf(participant);
      final TextPainter name = _names[index];
      UmlDrawing.paintLine(canvas, [
        Offset(x, _headHeight),
        Offset(x, height),
      ], isDashed: true);
      UmlDrawing.paintBox(
        canvas,
        Rect.fromLTWH(
          x - name.width / 2 - _nameInset,
          0,
          name.width + 2 * _nameInset,
          _headHeight,
        ),
      );
      name.paint(
        canvas,
        Offset(x - name.width / 2, (_headHeight - name.height) / 2),
      );
    }
    double top = _headHeight + 12;
    for (final (int, UmlMessage) indexed in _diagram.messages.indexed) {
      _paintMessage(canvas, indexed.$2, _labels[indexed.$1], top);
      top += _rowHeight(indexed);
    }
  }

  void _paintMessage(
    Canvas canvas,
    UmlMessage message,
    TextPainter label,
    double top,
  ) {
    final double from = _xOf(message.from);
    final double to = _xOf(message.to);
    final double lineY = top + label.height + _labelToLine;
    UmlDrawing.paintLabel(
      canvas,
      label,
      Offset(
        ((from + to) / 2 - label.width / 2).clamp(0, width - label.width),
        top,
      ),
    );
    final List<Offset> route = from == to
        ? [
            Offset(from, lineY),
            Offset(from + _loop.width, lineY),
            Offset(from + _loop.width, lineY + _loop.height),
            Offset(from, lineY + _loop.height),
          ]
        : [Offset(from, lineY), Offset(to, lineY)];
    UmlDrawing.paintLine(canvas, route, isDashed: message.isReply);
    UmlDrawing.paintEnd(
      canvas,
      message.isReply ? UmlLineEnd.openArrow : UmlLineEnd.filledArrow,
      tip: route.last,
      from: route[route.length - 2],
    );
  }
}

class const _SequencePainter(final _SequenceDrawing _drawing)
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => _drawing.paint(canvas);

  @override
  bool shouldRepaint(_SequencePainter earlier) => earlier._drawing != _drawing;
}
