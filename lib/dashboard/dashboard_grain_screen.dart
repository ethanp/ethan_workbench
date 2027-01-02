import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_trigger.dart';
import '../deploy/deploys_screen.dart';
import '../factory/factory_processes_screen.dart';
import 'dashboard_apps.dart';
import 'dashboard_feed.dart';
import 'dashboard_report.dart';
import 'dashboard_screen_link.dart';
import 'dashboard_style.dart';
import 'grain_charts.dart';
import 'mac_vitals.dart';

/// One grain in full: what is listed for it now, then its charts.
class const DashboardGrainScreen({
  super.key,
  required final DashboardGrain grain,
  required final DashboardFeed dashboard,
  required final DashboardApps apps,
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
        listenable: Listenable.merge([widget.dashboard, widget.apps]),
        builder: (context, _) {
          final DashboardReport report = widget.dashboard.report!;
          return EPageScrollView(
            selectable: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ELayout.spaceSm,
              children: [
                ..._listed(report),
                GrainCharts(
                  grain: widget.grain,
                  report: report,
                  apps: widget.apps,
                  range: _range,
                  now: clock.now(),
                  onFeedbackSelected: widget.onFeedbackSelected,
                ),
              ],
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
      MacVitals(trigger: widget.trigger, sessions: report.sessions),
      DashboardScreenLink(
        label: 'Processes',
        screen: () => FactoryProcessesScreen(trigger: widget.trigger),
      ),
    ],
  };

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
      'waiting' => (AlertKind.needsYou.icon, EColors.danger),
      'stuck' => (AlertKind.stuck.icon, EColors.warning),
      'working' => (Icons.play_arrow_rounded, EColors.success),
      // A state of another version, which the row names.
      _ => (Icons.help_outline_rounded, EColors.textMuted),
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
