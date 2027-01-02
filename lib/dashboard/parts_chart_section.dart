import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'dashboard_apps.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';
import 'figure_parts.dart';
import 'parts_chart.dart';

/// What a chart or a link has to say, in the color that says whether it is good
/// or bad news; no color when it is neither.
class const DashboardFinding(final String text, {final Color? color}) {
  static const none = DashboardFinding('No figures yet');
}

/// A chart under its title and what it shows. Selecting an hour or day tells
/// its parts and lists the records behind it; selecting it again puts them
/// away.
class const PartsChartSection({
  super.key,
  required final String title,
  required final DashboardFinding finding,
  required final FigureParts figures,
  required final DashboardRange range,
  required final DashboardApps apps,
  required final ValueChanged<String> onFeedbackSelected,
  final PartsChartForm form = PartsChartForm.stacked,
  final double chartHeight = 124,

  /// The series whose evidence is listed.
  final List<MeasureSeries> recorded = const [],
}) extends StatefulWidget {
  @override
  State<PartsChartSection> createState() => _PartsChartSectionState();
}

class _PartsChartSectionState() extends State<PartsChartSection> {
  static const _recordsListed = 6;

  DateTime? _selectedStart;

  @override
  Widget build(BuildContext context) {
    final DateTime? selected = widget.figures.starts.contains(_selectedStart)
        ? _selectedStart
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: ELayout.spaceSm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 5,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: ELayout.spaceSm,
            children: [
              Text(widget.title, style: DashboardText.sectionTitle),
              Expanded(
                child: Text(
                  widget.finding.text,
                  textAlign: TextAlign.end,
                  style: DashboardText.note.copyWith(
                    color: widget.finding.color,
                  ),
                ),
              ),
            ],
          ),
          if (widget.figures.isEmpty) ...[
            if (widget.finding != DashboardFinding.none)
              Text('Nothing in this range', style: DashboardText.note),
          ] else
            PartsChart(
              figures: widget.figures,
              form: widget.form,
              range: widget.range,
              height: widget.chartHeight,
              selectedStart: selected,
              onStartSelected: (start) => setState(
                () => _selectedStart = start == _selectedStart ? null : start,
              ),
            ),
          if (selected != null) ...[
            _partsAt(selected),
            ..._recordsAt(selected),
          ],
        ],
      ),
    );
  }

  Widget _partsAt(DateTime start) {
    final FigureParts figures = widget.figures;
    final bool isWhole =
        widget.form == PartsChartForm.stacked || figures.parts.length == 1;
    return Wrap(
      spacing: 10,
      runSpacing: 3,
      children: [
        Text(
          isWhole
              ? '${_moment(start)}: ${figures.measure.figure(figures.totalAt(start))}'
              : _moment(start),
          style: DashboardText.name,
        ),
        if (figures.parts.length > 1)
          // As the names run down the chart.
          for (final part in figures.parts.reversed)
            if (part.values[start] case final value?)
              Text(
                '${part.name} ${figures.measure.figure(value)}',
                style: DashboardText.detail.copyWith(color: part.color),
              ),
      ],
    );
  }

  Iterable<Widget> _recordsAt(DateTime start) =>
      [
            for (final series in widget.recorded)
              for (final record in series.evidence)
                if (widget.range.startOf(record.at) == start) (series, record),
          ]
          .sorted((left, right) => right.$2.at.compareTo(left.$2.at))
          .take(_recordsListed)
          .map((recorded) => _record(recorded.$1, recorded.$2));

  Widget _record(MeasureSeries series, MeasureEvidence record) {
    final String? feedbackId = record.feedbackId;
    final Widget line = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        spacing: ELayout.spaceSm,
        children: [
          Text(
            widget.range.isByHour
                ? DateFormat.Hm().format(record.at)
                : DateFormat.MMMd().add_Hm().format(record.at),
            style: DashboardText.note,
          ),
          if (series.subject case final app?
              when widget.apps.iconOf(app) != null)
            ProjectAppIconTile(iconPngBytes: widget.apps.iconOf(app), size: 14),
          Expanded(child: Text(record.label, style: DashboardText.note)),
          // Without a unit the record itself is the count.
          if (series.measure.unit.isNotEmpty)
            Text(
              series.measure.figure(record.value),
              style: DashboardText.note,
            ),
          if (feedbackId != null) Text('›', style: DashboardText.note),
        ],
      ),
    );
    if (feedbackId == null) return line;
    return InkWell(
      onTap: () => widget.onFeedbackSelected(feedbackId),
      child: line,
    );
  }

  String _moment(DateTime at) => widget.range.isByHour
      ? DateFormat.Hm().format(at)
      : DateFormat.MMMd().format(at);
}
