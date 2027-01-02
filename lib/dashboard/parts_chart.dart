import 'dart:math';

import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';
import 'figure_parts.dart';

/// How the parts of a figure share one chart.
enum PartsChartForm() {
  /// Layers that add up to the whole.
  stacked,

  /// A line each, for figures whose sum says nothing.
  lines,
}

/// Every part of a figure on one chart, each named at its right end by its icon
/// or name. Selecting a moment marks it.
class const PartsChart({
  super.key,
  required final FigureParts figures,
  required final PartsChartForm form,
  required final DashboardRange range,
  required final double height,
  required final DateTime? selectedStart,
  required final ValueChanged<DateTime> onStartSelected,
}) extends StatelessWidget {
  static const _axisWidth = 40.0;
  static const _dateHeight = 17.0;
  static const _iconSize = 17.0;
  static const _nameGap = 6.0;

  TextStyle _nameStyle(FigurePart part) =>
      DashboardText.name.copyWith(fontSize: 11, color: part.color);

  /// Room for the longest name, or for an icon.
  double _namesWidth(BuildContext context) => figures.parts
      .map((part) {
        if (part.iconPngBytes != null) return _iconSize;
        final painter = TextPainter(
          text: TextSpan(text: part.name, style: _nameStyle(part)),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        // Rounded up, or the last letter wraps.
        final double width = painter.width.ceilToDouble() + 1;
        painter.dispose();
        return width;
      })
      .fold(_iconSize, max);

  @override
  Widget build(BuildContext context) {
    // Names must not run into each other however many there are.
    final double plotHeight = max(
      height,
      figures.parts.length * (_iconSize + 1),
    );
    final double namesWidth = _namesWidth(context) + _nameGap;
    return LayoutBuilder(
      builder: (context, constraints) {
        final plot = EChartPlot(
          size: Size(constraints.maxWidth, plotHeight + _dateHeight),
          start: figures.starts.first,
          end: figures.starts.last,
          valueScale: _valueScale(),
          leftPadding: _axisWidth,
          rightPadding: namesWidth,
          topPadding: 0,
          bottomPadding: _dateHeight,
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) =>
              onStartSelected(_nearestStart(plot, details.localPosition.dx)),
          child: SizedBox(
            height: plotHeight + _dateHeight,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _PartsPainter(
                      plot: plot,
                      figures: figures,
                      form: form,
                      range: range,
                      selectedStart: selectedStart,
                    ),
                  ),
                ),
                for (final (part, middle) in _placedNames(plot))
                  Positioned(
                    left: plot.right + _nameGap,
                    top: middle - _iconSize / 2,
                    height: _iconSize,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: part.iconPngBytes == null
                          ? Text(part.name, style: _nameStyle(part))
                          : Semantics(
                              label: part.name,
                              child: ProjectAppIconTile(
                                iconPngBytes: part.iconPngBytes,
                                size: _iconSize,
                              ),
                            ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  EChartValueScale _valueScale() {
    final double highest = switch (form) {
      PartsChartForm.stacked => figures.highestTotal,
      PartsChartForm.lines =>
        figures.parts
            .map((part) => part.limit ?? 0)
            .fold(figures.highestValue, max),
    };
    if (figures.measure.unit != 'min' || highest < 45) {
      return EChartValueScale.nice(highest, targetTickCount: 3);
    }
    if (highest <= 60) return EChartValueScale.minuteTotals(highest);
    final int hoursApart = (highest / 180).ceil();
    final int steps = (highest / 60 / hoursApart).ceil();
    return EChartValueScale.fixed(
      min: 0,
      max: steps * hoursApart * 60,
      ticks: [for (var step = 0; step <= steps; step++) step * hoursApart * 60],
    );
  }

  DateTime _nearestStart(EChartPlot plot, double x) => figures.starts.reduce(
    (nearest, start) =>
        (plot.xForDate(start) - x).abs() < (plot.xForDate(nearest) - x).abs()
        ? start
        : nearest,
  );

  /// Each part with the height its name stands at: level with its end, or as
  /// near as leaves every name readable.
  List<(FigurePart, double)> _placedNames(EChartPlot plot) {
    final List<(FigurePart, double)> ends = [];
    var below = 0.0;
    for (final part in figures.parts) {
      final double value = form == PartsChartForm.stacked
          ? part.values[figures.starts.last] ?? 0
          : part.values.values.last;
      ends.add((
        part,
        plot.yForValue(
          form == PartsChartForm.stacked ? below + value / 2 : value,
        ),
      ));
      below += value;
    }
    // Top to bottom. Parts ending level keep the order they are stacked in.
    final List<(FigurePart, double)> names = ends.reversed.toList();
    if (form == PartsChartForm.lines) {
      names.sort((left, right) => left.$2.compareTo(right.$2));
    }
    const double apart = _iconSize + 1;
    double free = plot.top + _iconSize / 2;
    for (var index = 0; index < names.length; index++) {
      final (part, middle) = names[index];
      names[index] = (part, max(middle, free));
      free = names[index].$2 + apart;
    }
    free = plot.bottom - _iconSize / 2 + 2;
    for (var index = names.length - 1; index >= 0; index--) {
      final (part, middle) = names[index];
      names[index] = (part, min(middle, free));
      free = names[index].$2 - apart;
    }
    return names;
  }
}

class const _PartsPainter({
  required final EChartPlot plot,
  required final FigureParts figures,
  required final PartsChartForm form,
  required final DashboardRange range,
  required final DateTime? selectedStart,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final ground = Rect.fromLTRB(plot.left, plot.top, plot.right, plot.bottom);
    canvas.drawRRect(
      RRect.fromRectAndRadius(ground, const Radius.circular(5)),
      Paint()..color = EColors.surfaceInset.withValues(alpha: 0.7),
    );
    _paintValues(canvas);
    _paintMoments(canvas);
    switch (form) {
      case PartsChartForm.stacked:
        _paintLayers(canvas);
      case PartsChartForm.lines:
        _paintLines(canvas);
    }
    if (selectedStart case final selected?
        when figures.starts.length > 1 && figures.starts.contains(selected)) {
      final double x = plot.xForDate(selected);
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()
          ..color = EColors.textPrimary
          ..strokeWidth = 1,
      );
    }
  }

  /// A line across at each tick, and the unit beside the highest alone.
  void _paintValues(Canvas canvas) {
    final DashboardMeasure measure = figures.measure;
    for (final tick in plot.valueScale.ticks) {
      final double y = plot.yForValue(tick);
      if (tick > 0) {
        canvas.drawLine(
          Offset(plot.left, y),
          Offset(plot.right, y),
          Paint()..color = EChartAxis.gridLine,
        );
      }
      final bool isLongUnit =
          measure.unit == 'min' && tick >= 60 ||
          measure.unit == 'MB' && tick >= 1000;
      final String unit = tick == plot.valueScale.ticks.last
          ? switch (measure.unit) {
              '' => '',
              '%' || 'M' => measure.unit,
              _ => ' ${measure.unit}',
            }
          : '';
      final TextPainter caption = _laidOut(
        isLongUnit
            ? measure.figure(tick).replaceFirst('.0 ', ' ')
            : '${plot.valueScale.caption(tick)}$unit',
      );
      caption.paint(
        canvas,
        Offset(
          plot.left - caption.width - 5,
          // The top and bottom ones stay beside the plot.
          (y - caption.height / 2).clamp(
            plot.top - 1,
            plot.bottom - caption.height + 3,
          ),
        ),
      );
    }
  }

  /// The first, middle and last hour or day told.
  void _paintMoments(Canvas canvas) {
    final List<DateTime> starts = figures.starts;
    if (starts.length == 1) {
      final TextPainter caption = _laidOut(_moment(starts.single));
      caption.paint(
        canvas,
        Offset((plot.left + plot.right - caption.width) / 2, plot.bottom + 3),
      );
      return;
    }
    double free = double.negativeInfinity;
    final TextPainter last = _laidOut(_moment(starts.last));
    final double lastLeft = plot.right - last.width;
    last.paint(canvas, Offset(lastLeft, plot.bottom + 3));
    for (final start in {starts.first, starts[starts.length ~/ 2]}) {
      if (start == starts.last) continue;
      final TextPainter caption = _laidOut(_moment(start));
      final double left = max(
        plot.left,
        plot.xForDate(start) - caption.width / 2,
      );
      if (left < free || left + caption.width + 8 > lastLeft) continue;
      caption.paint(canvas, Offset(left, plot.bottom + 3));
      free = left + caption.width + 8;
    }
  }

  String _moment(DateTime start) {
    if (range.isByHour) return DateFormat.Hm().format(start);
    return DateUtils.isSameDay(start, clock.now())
        ? 'Today'
        : DateFormat.MMMd().format(start);
  }

  TextPainter _laidOut(String caption) => TextPainter(
    text: TextSpan(text: caption, style: EChartAxis.tickLabel),
    textDirection: TextDirection.ltr,
  )..layout();

  /// A single moment fills the width, as there is nothing to run from it to.
  List<Offset> _along(double Function(DateTime start) valueAt) {
    if (figures.starts.length == 1) {
      final double y = plot.yForValue(valueAt(figures.starts.single));
      return [Offset(plot.left, y), Offset(plot.right, y)];
    }
    return [
      for (final start in figures.starts)
        Offset(plot.xForDate(start), plot.yForValue(valueAt(start))),
    ];
  }

  void _paintLayers(Canvas canvas) {
    final Map<DateTime, double> below = {
      for (final start in figures.starts) start: 0,
    };
    for (final part in figures.parts) {
      final List<Offset> floor = _along((start) => below[start]!);
      for (final start in figures.starts) {
        below[start] = below[start]! + (part.values[start] ?? 0);
      }
      final List<Offset> top = _along((start) => below[start]!);
      canvas
        ..drawPath(
          Path()..addPolygon([...floor, ...top.reversed], true),
          Paint()..color = part.color.withValues(alpha: 0.55),
        )
        ..drawPath(
          Path()..addPolygon(top, false),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = part.color,
        );
    }
  }

  void _paintLines(Canvas canvas) {
    for (final part in figures.parts) {
      final List<Offset> points = [
        for (final MapEntry(key: start, :value) in part.values.entries)
          Offset(
            figures.starts.length == 1 ? plot.right : plot.xForDate(start),
            plot.yForValue(value),
          ),
      ];
      canvas
        ..drawPath(
          Path()..addPolygon(points, false),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 1.8
            ..color = part.color,
        )
        ..drawCircle(points.last, 2.6, Paint()..color = part.color);
      if (part.limit case final limit?) {
        final double y = plot.yForValue(limit);
        for (double x = plot.left; x < plot.right - 2; x += 6) {
          canvas.drawLine(
            Offset(x, y),
            Offset(x + 2.5, y),
            Paint()
              ..color = part.color
              ..strokeWidth = 1.2,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PartsPainter oldDelegate) =>
      !identical(oldDelegate.figures, figures) ||
      oldDelegate.plot.width != plot.width ||
      oldDelegate.plot.height != plot.height ||
      oldDelegate.selectedStart != selectedStart;
}
