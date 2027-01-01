import 'dart:math';

import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_report.dart';
import 'dashboard_style.dart';

/// The line of one measure over the shown range, small enough for a card's row.
class const MeasureSparkline({
  super.key,
  required final MeasureSeries series,
  required final DashboardRange range,
  required final DateTime now,
}) extends StatelessWidget {
  static const _size = Size(56, 18);

  @override
  Widget build(BuildContext context) {
    final List<MeasurePoint> points = range.points(series, now);
    if (points.length < 2) return SizedBox.fromSize(size: _size);
    final double top = points.map((point) => point.value).max;
    final double bottom = points.map((point) => point.value).min;
    final double room = top == bottom ? 1 : (top - bottom) * 0.1;
    return SizedBox.fromSize(
      size: _size,
      child: IgnorePointer(
        child: EChart<DateTime>(
          start: points.first.start,
          end: points.last.start,
          valueScale: EChartValueScale(
            min: bottom - room,
            max: top + room,
            ticks: const [],
          ),
          leftPadding: 0,
          topPadding: 1,
          bottomPadding: 1,
          paintsAxes: false,
          series: [
            EChartSeries.line(
              id: series.measure.name,
              color: series.isOverLimit ? EColors.warning : EColors.accentGlow,
              points: [
                for (final point in points)
                  EChartPoint(
                    date: point.start,
                    value: point.value,
                    id: point.start,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One measure charted, its limit a dotted line. Selecting a point lists the
/// records behind it.
class const MeasureChartCard({
  super.key,
  required final MeasureSeries series,
  required final DashboardRange range,
  required final DateTime now,
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatefulWidget {
  @override
  State<MeasureChartCard> createState() => _MeasureChartCardState();
}

class _MeasureChartCardState() extends State<MeasureChartCard> {
  static const _chartHeight = 110.0;
  static const _recordsListed = 6;

  DateTime? _selectedStart;

  @override
  Widget build(BuildContext context) {
    final MeasureSeries series = widget.series;
    final List<MeasurePoint> points = widget.range.points(series, widget.now);
    return ECard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(series.measure.title, style: DashboardText.name),
              ),
              if (series.latest case final latest?)
                Text(
                  series.measure.figure(latest),
                  style: DashboardText.figure.copyWith(
                    color: series.isOverLimit ? EColors.warning : null,
                  ),
                ),
            ],
          ),
          Text(_caption(series), style: DashboardText.note),
          if (points.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: ELayout.spaceSm),
              child: Text('Nothing in this range', style: DashboardText.note),
            )
          else ...[
            ELayout.vSpace.xs,
            SizedBox(height: _chartHeight, child: _chart(points)),
            ..._records(points),
          ],
        ],
      ),
    );
  }

  String _caption(MeasureSeries series) => [
    if (series.days.firstOrNull case final first?)
      'From ${DateFormat.MMMd().format(first.start)}',
    if (series.limit case final limit?) 'limit ${series.measure.figure(limit)}',
  ].join(' · ');

  Widget _chart(List<MeasurePoint> points) {
    final MeasureSeries series = widget.series;
    final double? limit = series.limit;
    // A single figure still needs a span to stand in.
    final DateTime start = widget.now.subtract(widget.range.length);
    final EChartValueScale scale = EChartValueScale.nice(
      [...points.map((point) => point.value), ?limit].max,
      targetTickCount: 3,
    );
    return EChart<DateTime>(
      start: start,
      end: widget.now,
      valueScale: scale,
      onPointSelected: (selected) =>
          setState(() => _selectedStart = selected?.date),
      series: [
        if (limit != null)
          EChartSeries.line(
            id: 'limit',
            color: EColors.warning,
            dash: EChartStrokeDash.dotted,
            hits: EChartPointHits.ignore,
            points: [
              EChartPoint(date: start, value: limit, id: start),
              EChartPoint(date: widget.now, value: limit, id: widget.now),
            ],
          ),
        EChartSeries.lineAndDots(
          id: series.measure.name,
          color: EColors.accentGlow,
          points: [
            for (final point in points)
              EChartPoint(
                date: point.start,
                value: point.value,
                id: point.start,
                dotRadius: point.start == _selectedStart ? 4 : 2,
              ),
          ],
        ),
      ],
    );
  }

  /// The records behind the selected point, or the newest ones.
  List<Widget> _records(List<MeasurePoint> points) {
    final MeasurePoint? selected = points.firstWhereOrNull(
      (point) => point.start == _selectedStart,
    );
    final List<MeasureEvidence> records = widget.series.evidence
        .where(
          (record) =>
              selected == null || widget.range.covers(selected, record.at),
        )
        .take(_recordsListed)
        .toList();
    return [
      if (selected != null)
        Text(
          '${_moment(selected.start)}: '
          '${widget.series.measure.figure(selected.value)}',
          style: DashboardText.detail,
        ),
      for (final record in records) _record(record),
    ];
  }

  Widget _record(MeasureEvidence record) {
    final Widget line = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${_moment(record.at)}  ${record.label}',
              style: DashboardText.note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ELayout.hSpace.sm,
          Text(
            widget.series.measure.figure(record.value),
            style: DashboardText.note,
          ),
          SizedBox(
            width: 12,
            child: record.feedbackId == null
                ? null
                : Text(
                    '›',
                    textAlign: TextAlign.end,
                    style: DashboardText.note,
                  ),
          ),
        ],
      ),
    );
    final String? feedbackId = record.feedbackId;
    if (feedbackId == null) return line;
    return InkWell(
      onTap: () => widget.onFeedbackSelected(feedbackId),
      child: line,
    );
  }

  String _moment(DateTime at) => widget.range == DashboardRange.day
      ? DateFormat.Hm().format(at)
      : DateFormat.MMMd().format(at);
}

/// Cards in as many equal columns as fit at [narrowest] or wider, each column
/// as tall as its own cards.
class const DashboardCardColumns({
  super.key,
  required final List<Widget> cards,
  final double narrowest = 340,
  final int mostColumns = 3,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final int columns = max(
          1,
          min(mostColumns, constraints.maxWidth ~/ narrowest),
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: ELayout.spaceSm,
          children: [
            for (var column = 0; column < columns; column++)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: ELayout.spaceSm,
                  children: [
                    for (
                      var index = column;
                      index < cards.length;
                      index += columns
                    )
                      cards[index],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
