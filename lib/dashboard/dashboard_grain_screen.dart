import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_trigger.dart';
import '../deploy/deploys_screen.dart';
import '../factory/factory_processes_screen.dart';
import 'dashboard_feed.dart';
import 'dashboard_report.dart';
import 'dashboard_screen_link.dart';
import 'dashboard_style.dart';
import 'mac_vitals.dart';
import 'measure_chart.dart';

/// One grain in full: what is listed for it now, then a chart of each of its
/// measures, app by app where they are measured per app.
class const DashboardGrainScreen({
  super.key,
  required final DashboardGrain grain,
  required final DashboardFeed dashboard,
  required final DeployTrigger trigger,
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatefulWidget {
  @override
  State<DashboardGrainScreen> createState() => _DashboardGrainScreenState();
}

class _DashboardGrainScreenState() extends State<DashboardGrainScreen> {
  DashboardRange _range = DashboardRange.week;

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: 1200,
      appBar: EAppHeader(
        title: widget.grain.title,
        actions: [
          _RangeControl(
            range: _range,
            onRangeSelected: (range) => setState(() => _range = range),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.dashboard,
        builder: (context, _) {
          final DashboardReport report = widget.dashboard.report!;
          return EPageScrollView(
            selectable: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ELayout.spaceSm,
              children: [..._listed(report), ..._charts(report)],
            ),
          );
        },
      ),
    );
  }

  /// What the grain shows besides its charts.
  List<Widget> _listed(DashboardReport report) => switch (widget.grain) {
    DashboardGrain.tasks => [
      Text(
        'No journey runs yet. Each task is charted here once the journey '
        'runner records one.',
        style: DashboardText.detail,
      ),
    ],
    DashboardGrain.apps => const [],
    DashboardGrain.agents => [_sessions(report)],
    DashboardGrain.factory => [
      DashboardScreenLink(
        label: 'Deploys',
        screen: () => DeploysScreen(trigger: widget.trigger),
      ),
    ],
    DashboardGrain.mac => [
      MacVitals(trigger: widget.trigger),
      DashboardScreenLink(
        label: 'Processes',
        screen: () => FactoryProcessesScreen(trigger: widget.trigger),
      ),
    ],
  };

  List<Widget> _charts(DashboardReport report) {
    final Map<String?, List<MeasureSeries>> bySubject = groupBy(
      report.seriesOf(widget.grain).sortedBy<num>((each) => each.measure.index),
      (series) => series.subject,
    );
    final DateTime now = clock.now();
    if (bySubject.isEmpty && widget.grain != DashboardGrain.tasks) {
      return [Text('No figures recorded yet.', style: DashboardText.note)];
    }
    Widget chart(MeasureSeries series) => MeasureChartCard(
      key: ValueKey((series.measure, series.subject)),
      series: series,
      range: _range,
      now: now,
      onFeedbackSelected: widget.onFeedbackSelected,
    );
    if (widget.grain != DashboardGrain.apps) {
      return [
        DashboardCardColumns(
          mostColumns: 2,
          narrowest: 360,
          cards: [
            for (final series in bySubject.values.expand((each) => each))
              chart(series),
          ],
        ),
      ];
    }
    // App by app, side by side where there is room.
    return [
      DashboardCardColumns(
        narrowest: 300,
        cards: [
          for (final subject in bySubject.keys.sortedBy((key) => key ?? ''))
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ELayout.spaceSm,
              children: [
                Text(
                  (subject ?? '').capitalize,
                  style: DashboardText.sectionTitle,
                ),
                for (final series in bySubject[subject]!) chart(series),
              ],
            ),
        ],
      ),
    ];
  }

  Widget _sessions(DashboardReport report) {
    return ECard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (report.sessions.isEmpty)
            Text('No session is working', style: DashboardText.note),
          for (final session in report.sessions) _session(session),
        ],
      ),
    );
  }

  Widget _session(DashboardSession session) {
    final (IconData icon, Color color) = switch (session.state) {
      'waiting' => (AlertKind.needsYou.icon, AlertKind.needsYou.color),
      'stuck' => (AlertKind.stuck.icon, AlertKind.stuck.color),
      _ => (Icons.play_arrow_rounded, EColors.success),
    };
    final Widget row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: color),
          ELayout.hSpace.sm,
          SizedBox(
            width: 60,
            child: Text(
              session.state.capitalize,
              style: DashboardText.name.copyWith(color: color),
            ),
          ),
          ELayout.hSpace.sm,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(session.name, style: DashboardText.detail),
                Text(session.detail, style: DashboardText.note),
              ],
            ),
          ),
          if (session.feedbackId != null) Text('›', style: DashboardText.note),
        ],
      ),
    );
    final String? feedbackId = session.feedbackId;
    if (feedbackId == null) return row;
    return InkWell(
      onTap: () => widget.onFeedbackSelected(feedbackId),
      child: row,
    );
  }
}

/// Day, Week or Month: how far back the charts reach.
class const _RangeControl({
  required final DashboardRange range,
  required final ValueChanged<DashboardRange> onRangeSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final each in DashboardRange.values)
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              foregroundColor: each == range
                  ? EColors.textPrimary
                  : EColors.textMuted,
              backgroundColor: each == range
                  ? EColors.accentSoft
                  : Colors.transparent,
              textStyle: DashboardText.name,
            ),
            onPressed: () => onRangeSelected(each),
            child: Text(each.label),
          ),
      ],
    );
  }
}
