import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/uml_diagram.dart';
import 'campaign_style.dart';
import 'uml_class_layout.dart';
import 'uml_drawing.dart';

extension on UmlRelationKind {
  /// Drawn at the class the relation starts at, if at all.
  UmlLineEnd? get startEnd =>
      this == UmlRelationKind.composition ? UmlLineEnd.filledDiamond : null;

  UmlLineEnd get targetEnd => this == UmlRelationKind.inheritance
      ? UmlLineEnd.hollowTriangle
      : UmlLineEnd.openArrow;
}

class const UmlClassDiagramView({
  super.key,
  required final UmlClassDiagram diagram,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final double width = constraints.maxWidth;
      final double roomForClass = UmlClassLayout.maxClassWidth(diagram, width);
      final Map<String, _ClassText> texts = {
        for (final each in diagram.classes)
          each.name: _ClassText(
            each,
            maxWidth: roomForClass,
            textScaler: MediaQuery.textScalerOf(context),
          ),
      };
      final layout = UmlClassLayout(
        diagram: diagram,
        classSizes: {
          for (final MapEntry(key: name, value: text) in texts.entries)
            name: text.size,
        },
        width: width,
      );
      return CustomPaint(
        size: Size(width, layout.height),
        painter: _ClassDiagramPainter(
          layout,
          texts,
          textScaler: MediaQuery.textScalerOf(context),
        ),
      );
    },
  );
}

/// The lines of text in a class's box.
class _ClassText(
  final UmlClass _umlClass, {
  required final double _maxWidth,
  required final TextScaler _textScaler,
}) {
  static const _inset = 9.0;
  static const _afterName = 9.0;

  late final double _textWidth = _maxWidth - 2 * _inset;
  late final TextPainter? _stereotype = _umlClass.stereotype.isEmpty
      ? null
      : _line('«${_umlClass.stereotype}»', UmlDrawing.label);
  late final TextPainter _name = _line(_umlClass.name, CampaignText.name);
  late final List<TextPainter> _members = [
    for (final member in _umlClass.members)
      _line(member, CampaignText.code.copyWith(height: 1.35)),
  ];

  TextPainter _line(String text, TextStyle style) => UmlDrawing.laidOut(
    text,
    style,
    textScaler: _textScaler,
    maxWidth: _textWidth,
  );

  late final double _headHeight = _name.height + (_stereotype?.height ?? 0);

  late final Size size = Size(
    math.max(
      72,
      [_name, ?_stereotype, ..._members].map((line) => line.width).max +
          2 * _inset,
    ),
    _headHeight +
        2 * 6 +
        (_members.isEmpty
            ? 0
            : _afterName + _members.map((member) => member.height).sum),
  );

  void paint(Canvas canvas, Rect rect) {
    UmlDrawing.paintBox(canvas, rect);
    double top = rect.top + 6;
    for (final head in [?_stereotype, _name]) {
      head.paint(canvas, Offset(rect.center.dx - head.width / 2, top));
      top += head.height;
    }
    if (_members.isEmpty) return;
    canvas.drawLine(
      Offset(rect.left, top + _afterName / 2),
      Offset(rect.right, top + _afterName / 2),
      Paint()..color = UmlDrawing.boxBorder,
    );
    top += _afterName;
    for (final member in _members) {
      member.paint(canvas, Offset(rect.left + _inset, top));
      top += member.height;
    }
  }
}

class const _ClassDiagramPainter(
  final UmlClassLayout _layout,
  final Map<String, _ClassText> _texts, {
  required final TextScaler _textScaler,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    for (final placed in _layout.relations) {
      final UmlRelationKind kind = placed.relation.kind;
      UmlDrawing.paintLine(
        canvas,
        placed.route,
        isDashed: kind == UmlRelationKind.dependency,
      );
    }
    for (final MapEntry(key: name, value: rect) in _layout.classRects.entries) {
      _texts[name]!.paint(canvas, rect);
    }
    for (final placed in _layout.relations) {
      final UmlRelationKind kind = placed.relation.kind;
      if (kind.startEnd case final startEnd?) {
        UmlDrawing.paintEnd(
          canvas,
          startEnd,
          tip: placed.route.first,
          from: placed.route[1],
        );
      }
      UmlDrawing.paintEnd(
        canvas,
        kind.targetEnd,
        tip: placed.route.last,
        from: placed.route[placed.route.length - 2],
      );
      if (placed.relation.label.isEmpty) continue;
      final TextPainter label = UmlDrawing.laidOut(
        placed.relation.label,
        UmlDrawing.label.copyWith(color: EColors.textTertiary),
        textScaler: _textScaler,
        maxWidth: size.width,
      );
      UmlDrawing.paintLabel(
        canvas,
        label,
        Offset(
          (placed.labelCenter.dx - label.width / 2).clamp(
            0,
            size.width - label.width,
          ),
          placed.labelCenter.dy - label.height / 2,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_ClassDiagramPainter earlier) =>
      earlier._layout != _layout;
}
