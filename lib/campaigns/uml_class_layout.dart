import 'dart:math' as math;
import 'dart:ui';

import 'package:collection/collection.dart';

import '../feedback_service/uml_diagram.dart';

/// Where a relation runs, and where its label goes.
class const PlacedRelation({
  required final UmlRelation relation,

  /// Corner to corner, from the class it starts at to the one it ends at.
  required final List<Offset> route,

  /// The middle of its label, on a stretch of the route no other label is on.
  required final Offset labelCenter,
});

/// Places the classes of a diagram in rows, owners and parents above, and runs
/// the relations between the rows and beside them, so that none crosses a
/// class. It always fits the width it is given: what is too wide for a row goes
/// on to the next.
class UmlClassLayout({
  required final UmlClassDiagram _diagram,

  /// By name. None may be wider than [maxClassWidth] of the width.
  required final Map<String, Size> _classSizes,
  required final double width,
}) {
  static const _between = 14.0;
  static const _trackHeight = 16.0;
  static const _gapPadding = 12.0;
  static const _laneWidth = 10.0;

  /// The widest a class may be for the relations beside the rows to fit too.
  static double maxClassWidth(UmlClassDiagram diagram, double width) =>
      width - 2 * _laneWidth * (diagram.relations.length + 1);

  final Map<String, Rect> classRects = {};
  final List<PlacedRelation> relations = [];
  late final double height;

  late final List<UmlRelation> _drawn = [
    for (final relation in _diagram.relations)
      if (relation.from != relation.to) relation,
  ];

  /// Relations ordered for a side of a class by where they lead.
  final Map<(String, bool), List<UmlRelation>> _portsOf = {};
  late final Map<String, int> _rowOf;
  late final Map<UmlRelation, double> _laneOf;

  this {
    final List<List<String>> rows = _rows();
    _rowOf = {
      for (final (index, row) in rows.indexed)
        for (final name in row) name: index,
    };
    final List<UmlRelation> beside = [
      for (final relation in _drawn)
        if (_gapAfter(relation) != _gapBefore(relation)) relation,
    ];
    final List<double> gaps = [
      for (var gap = 0; gap <= rows.length; gap++) _gapHeight(gap),
    ];
    double top = gaps.first;
    for (final (index, row) in rows.indexed) {
      final double rowWidth =
          row.map((name) => _classSizes[name]!.width).sum +
          _between * (row.length - 1);
      double left = (width - rowWidth) / 2;
      final double rowHeight = row.map((name) => _classSizes[name]!.height).max;
      for (final name in row) {
        final Size size = _classSizes[name]!;
        classRects[name] = Offset(left, top) & Size(size.width, rowHeight);
        left += size.width + _between;
      }
      top += rowHeight + gaps[index + 1];
    }
    height = top;
    _laneOf = _lanes(beside);
    _orderPorts();
    for (final relation in _drawn) {
      relations.add(_placed(relation));
    }
  }

  /// Above and below as they are drawn: a parent stands over what extends it.
  (String, String) _overUnder(UmlRelation relation) =>
      relation.kind == UmlRelationKind.inheritance
      ? (relation.to, relation.from)
      : (relation.from, relation.to);

  /// Each class a level under the lowest that is over it. A relation that
  /// closes a circle does not count.
  Map<String, int> _levels() {
    final Map<String, List<String>> over = {
      for (final each in _diagram.classes) each.name: [],
    };
    for (final relation in _drawn) {
      final (String upper, String lower) = _overUnder(relation);
      if (!_reaches(over, from: upper, to: lower)) over[lower]!.add(upper);
    }
    final Map<String, int> levels = {};
    int levelOf(String name) =>
        levels[name] ??= (over[name]!.map(levelOf).maxOrNull ?? -1) + 1;
    for (final each in _diagram.classes) {
      levelOf(each.name);
    }
    return levels;
  }

  /// Whether [to] is over [from] already.
  static bool _reaches(
    Map<String, List<String>> over, {
    required String from,
    required String to,
  }) =>
      from == to ||
      over[from]!.any((upper) => _reaches(over, from: upper, to: to));

  List<List<String>> _rows() {
    final Map<String, int> levels = _levels();
    final double room = width - 2 * _laneWidth * (_drawn.length + 1);
    final List<List<String>> rows = [];
    final Map<String, double> centerOf = {};
    for (var level = 0; level <= levels.values.max; level++) {
      final List<String> names = [
        for (final each in _diagram.classes)
          if (levels[each.name] == level) each.name,
      ];
      // Under what it is related to, so that relations cross less.
      double pull(String name) {
        final Iterable<double> placed = _drawn
            .where((each) => each.from == name || each.to == name)
            .map((each) => centerOf[each.from == name ? each.to : each.from])
            .nonNulls;
        return placed.isEmpty ? .5 : placed.average;
      }

      final List<String> ordered = names.sortedBy<num>(pull);
      List<String> row = [];
      double used = 0;
      for (final name in ordered) {
        final double classWidth = _classSizes[name]!.width;
        if (row.isNotEmpty && used + _between + classWidth > room) {
          rows.add(row);
          row = [];
          used = 0;
        }
        used += classWidth + (row.isEmpty ? 0 : _between);
        row.add(name);
      }
      rows.add(row);
      for (final (index, name) in ordered.indexed) {
        centerOf[name] = (index + .5) / ordered.length;
      }
    }
    return rows;
  }

  bool _leavesBelow(UmlRelation relation) =>
      _rowOf[relation.to]! >= _rowOf[relation.from]!;

  bool _entersAbove(UmlRelation relation) =>
      _rowOf[relation.to]! > _rowOf[relation.from]!;

  /// The gap it leaves into; gap 0 is above the first row.
  int _gapAfter(UmlRelation relation) =>
      _rowOf[relation.from]! + (_leavesBelow(relation) ? 1 : 0);

  /// The gap it arrives from.
  int _gapBefore(UmlRelation relation) =>
      _rowOf[relation.to]! + (_entersAbove(relation) ? 0 : 1);

  /// The relations that run along a gap, each on a track of its own.
  List<UmlRelation> _tracksIn(int gap) => [
    for (final relation in _drawn)
      if (_gapAfter(relation) == gap || _gapBefore(relation) == gap) relation,
  ];

  double _gapHeight(int gap) => switch (_tracksIn(gap).length) {
    0 => gap == 0 || gap > _rowOf.values.max ? 1 : _gapPadding,
    final tracks => 2 * _gapPadding + tracks * _trackHeight,
  };

  double _trackY(int gap, UmlRelation relation) {
    final Iterable<Rect> above = classRects.entries
        .where((entry) => _rowOf[entry.key] == gap - 1)
        .map((entry) => entry.value);
    final double top = above.isEmpty ? 0 : above.first.bottom;
    return top +
        _gapPadding +
        (_tracksIn(gap).indexOf(relation) + .5) * _trackHeight;
  }

  /// Beside the rows, left and right in turn, where the relations between rows
  /// that are not neighbors run.
  Map<UmlRelation, double> _lanes(List<UmlRelation> beside) => {
    for (final (index, relation) in beside.indexed)
      relation: index.isEven
          ? width - _laneWidth * (index ~/ 2 + .5)
          : _laneWidth * (index ~/ 2 + .5),
  };

  void _orderPorts() {
    for (final relation in _drawn) {
      _portsOf
          .putIfAbsent((relation.from, _leavesBelow(relation)), () => [])
          .add(relation);
      _portsOf
          .putIfAbsent((relation.to, !_entersAbove(relation)), () => [])
          .add(relation);
    }
    for (final MapEntry(key: (name, _), value: ports) in _portsOf.entries) {
      ports.sortBy<num>(
        (relation) =>
            _laneOf[relation] ??
            classRects[relation.from == name ? relation.to : relation.from]!
                .center
                .dx,
      );
    }
  }

  Offset _port(String name, UmlRelation relation, {required bool isBelow}) {
    final Rect rect = classRects[name]!;
    final List<UmlRelation> ports = _portsOf[(name, isBelow)]!;
    return Offset(
      rect.left +
          rect.width * (ports.indexOf(relation) + 1) / (ports.length + 1),
      isBelow ? rect.bottom : rect.top,
    );
  }

  PlacedRelation _placed(UmlRelation relation) {
    final Offset start = _port(
      relation.from,
      relation,
      isBelow: _leavesBelow(relation),
    );
    final Offset end = _port(
      relation.to,
      relation,
      isBelow: !_entersAbove(relation),
    );
    final double leavesAt = _trackY(_gapAfter(relation), relation);
    final double? lane = _laneOf[relation];
    final double turnsAt = lane ?? end.dx;
    return PlacedRelation(
      relation: relation,
      route: [
        start,
        Offset(start.dx, leavesAt),
        Offset(turnsAt, leavesAt),
        if (lane != null) ...[
          Offset(lane, _trackY(_gapBefore(relation), relation)),
          Offset(end.dx, _trackY(_gapBefore(relation), relation)),
        ],
        end,
      ],
      labelCenter: Offset(
        (math.min(start.dx, turnsAt) + math.max(start.dx, turnsAt)) / 2,
        leavesAt,
      ),
    );
  }
}
