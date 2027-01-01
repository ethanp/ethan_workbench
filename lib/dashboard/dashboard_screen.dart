import 'dart:async';

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../backups/backup_status_screen.dart';
import '../backups/backup_watch.dart';
import '../checks/slow_checks_screen.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/deploys_screen.dart';
import '../feedback/received_feedback_feed.dart';
import '../phone/server_unreachable_notice.dart';
import '../self_improvement/self_improvement_card.dart';
import 'dashboard_feed.dart';
import 'dashboard_grain_screen.dart';
import 'dashboard_line.dart';
import 'dashboard_report.dart';
import 'dashboard_room_line.dart';
import 'dashboard_screen_link.dart';
import 'dashboard_style.dart';
import 'factory_lanes.dart';
import 'measure_chart.dart';
import 'since_you_looked_card.dart';

/// Whether everything is running smoothly: whether there is room for more work,
/// the alerts, the factory's lanes over the past day, what got better since the
/// last look, then each grain's headline figures, which open into its charts,
/// and the way to the slow checks.
class const DashboardScreen({
  super.key,
  required final DashboardFeed dashboard,
  required final DeployTrigger trigger,
  required final ReceivedFeedbackFeed feedback,

  /// Opens the page of a piece of feedback over this one.
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatefulWidget {
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState() extends State<DashboardScreen> {
  /// Narrower than this, a grain is one line and an alert two.
  static const _narrowestWide = 600.0;

  /// On screen this long, the Dashboard counts as looked at.
  static const _lookTakes = Duration(seconds: 5);

  bool _isOnScreen = false;
  Timer? _look;
  late final AppLifecycleListener _appVisibility;

  DashboardRange _range = DashboardRange.week;
  bool _showsDismissed = false;

  /// Keeps the lanes, and where they are scrolled to, as the layout changes.
  final _lanes = GlobalKey<FactoryLanesState>();

  @override
  void initState() {
    super.initState();
    _appVisibility = AppLifecycleListener(
      onHide: () => _look?.cancel(),
      onShow: () {
        if (_isOnScreen) _beginVisit();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A hidden tab runs no tickers.
    final bool isOnScreen = TickerMode.valuesOf(context).enabled;
    widget.dashboard.isOnScreen = isOnScreen;
    if (isOnScreen == _isOnScreen) return;
    _isOnScreen = isOnScreen;
    isOnScreen ? _beginVisit() : _look?.cancel();
  }

  void _beginVisit() {
    _look?.cancel();
    unawaited(widget.dashboard.readLastLook());
    _look = Timer(_lookTakes, () {
      // Off while the window is minimized or hidden.
      if (SchedulerBinding.instance.framesEnabled) {
        unawaited(widget.dashboard.readLastLook(isLook: true));
      }
    });
  }

  @override
  void dispose() {
    _look?.cancel();
    _appVisibility.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: 1200,
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'Dashboard',
        actions: [
          DashboardRangeControl(
            range: _range,
            onRangeSelected: (range) => setState(() => _range = range),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.dashboard,
        builder: (context, _) => _body(),
      ),
    );
  }

  Widget _body() {
    final DashboardReport? report = widget.dashboard.report;
    final Object? macError = widget.dashboard.macError;
    if (report == null) {
      if (macError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return ServerLoadFailureView(
        screenName: 'Dashboard',
        error: macError,
        onRetry: () => widget.dashboard.load(),
      );
    }
    return EPullToRefresh(
      onRefresh: () async {
        await (widget.dashboard.load(), _lanes.currentState!.read()).wait;
      },
      child: EPageScrollView(
        selectable: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool isCompact = constraints.maxWidth < _narrowestWide;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ELayout.spaceSm,
              children: [
                if (macError != null)
                  Text(
                    'The Mac is not answering. As of '
                    '${report.readAt.relativeTimeAgo()}.',
                    style: DashboardText.detail.copyWith(
                      color: EColors.warning,
                    ),
                  ),
                _roomAndAlerts(report, isCompact: isCompact),
                FactoryLanes(
                  key: _lanes,
                  trigger: widget.trigger,
                  feedback: widget.feedback,
                  onFeedbackSelected: widget.onFeedbackSelected,
                ),
                SinceYouLookedCard(
                  changes: report.changes,
                  mark: widget.dashboard.lastLookMark,
                  isCompact: isCompact,
                  onRepairSelected: _showDeploys,
                  onFeedbackSelected: widget.onFeedbackSelected,
                ),
                if (report.selfImprovement case final status?)
                  SelfImprovementCard(
                    status: status,
                    now: clock.now(),
                    onSwitched:
                        macError == null &&
                            widget.trigger.switchSelfImprovement != null
                        ? widget.dashboard.switchSelfImprovement
                        : null,
                    onFeedbackSelected: widget.onFeedbackSelected,
                  ),
                if (isCompact)
                  _grainLines(report)
                else
                  DashboardCardColumns(
                    narrowest: 300,
                    cards: [
                      for (final grain in DashboardGrain.values)
                        _grainCard(report, grain),
                    ],
                  ),
                DashboardScreenLink(
                  label: 'Slow checks',
                  screen: () => SlowChecksScreen(
                    fetchSlowChecks: widget.trigger.fetchSlowChecks,
                    feedbackService: widget.feedback.service,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _roomAndAlerts(DashboardReport report, {required bool isCompact}) {
    final List<DashboardAlert> alerts = widget.dashboard.alerts;
    final List<DashboardAlert> dismissed = widget.dashboard.dismissedAlerts;
    return ECard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DashboardRoomLine(room: report.room, isCompact: isCompact),
          if (alerts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(
                'Nothing needs you and nothing is wrong.',
                style: DashboardText.note,
              ),
            ),
          for (final alert in alerts) _alert(alert, isCompact: isCompact),
          if (dismissed.isNotEmpty) ...[
            _dismissedToggle(dismissed.length),
            if (_showsDismissed)
              for (final alert in dismissed)
                _alert(alert, isCompact: isCompact, isDismissed: true),
          ],
          if (widget.dashboard.mutedOnPhone case final muted?)
            _phoneSwitches(muted),
        ],
      ),
    );
  }

  /// Which red kinds reach the iPhone.
  Widget _phoneSwitches(Set<AlertKind> muted) {
    return Padding(
      padding: const EdgeInsets.only(top: ELayout.spaceSm),
      child: Wrap(
        spacing: ELayout.spaceSm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Send to iPhone', style: DashboardText.note),
          for (final kind in AlertKind.values)
            if (kind.isRed) _phoneSwitch(kind, isOn: !muted.contains(kind)),
        ],
      ),
    );
  }

  Widget _phoneSwitch(AlertKind kind, {required bool isOn}) {
    final Color color = isOn ? EColors.accentGlow : EColors.textMuted;
    return InkWell(
      onTap: () => widget.dashboard.switchPhoneAlerts(kind, isOn: !isOn),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Icon(
              isOn
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 14,
              color: color,
            ),
            Text(
              kind.label,
              style: DashboardText.detail.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dismissedToggle(int count) {
    return InkWell(
      onTap: () => setState(() => _showsDismissed = !_showsDismissed),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(
              _showsDismissed
                  ? Icons.expand_more_rounded
                  : Icons.chevron_right_rounded,
              size: 15,
              color: EColors.textMuted,
            ),
            ELayout.hSpace.sm,
            Text('$count dismissed', style: DashboardText.note),
          ],
        ),
      ),
    );
  }

  /// A line that opens its evidence, with Dismiss, or Restore, at its end.
  Widget _alert(
    DashboardAlert alert, {
    required bool isCompact,
    bool isDismissed = false,
  }) {
    return DashboardLine(
      icon: alert.kind.icon,
      color: isDismissed ? EColors.textMuted : alert.kind.color,
      label: alert.kind.label,
      title: alert.title,
      detail: alert.detail,
      at: alert.since,
      isCompact: isCompact,
      isMuted: isDismissed,
      onActivated: () => _showEvidence(alert),
      action: isDismissed
          ? _alertAction(
              'Restore',
              Icons.undo_rounded,
              () => widget.dashboard.restore(alert),
            )
          : _alertAction(
              'Dismiss',
              Icons.close_rounded,
              () => widget.dashboard.dismiss(alert),
            ),
    );
  }

  /// The one press at an alert line's end.
  Widget _alertAction(
    String name,
    IconData icon,
    Future<void> Function() change,
  ) {
    return Tooltip(
      message: name,
      child: InkWell(
        onTap: () => _tellHomeServer(change()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 5, 2, 5),
          child: Icon(icon, size: 15, color: EColors.textMuted),
        ),
      ),
    );
  }

  Future<void> _tellHomeServer(Future<void> change) async {
    try {
      await change;
    } on Exception catch (error) {
      if (!mounted) return;
      context.showInfoOrErrorAlert('Not saved: $error', isError: true);
    }
  }

  /// The phone's way: one line a grain, saying how it stands.
  Widget _grainLines(DashboardReport report) {
    return ECard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        children: [
          for (final grain in DashboardGrain.values)
            InkWell(
              onTap: () => _showGrain(grain),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    SizedBox(
                      width: 72,
                      child: Text(
                        grain.title,
                        style: DashboardText.sectionTitle,
                      ),
                    ),
                    Expanded(child: _headlineState(report, grain)),
                    ELayout.hSpace.sm,
                    Text('›', style: DashboardText.note),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _headlineState(DashboardReport report, DashboardGrain grain) {
    final List<DashboardAlert> alerts = [
      for (final alert in widget.dashboard.alerts)
        if (alert.grain == grain) alert,
    ];
    final (String state, Color? color) = alerts.isNotEmpty
        ? (
            '${alerts.length} ${alerts.length == 1 ? 'alert' : 'alerts'}',
            alerts.first.kind.color,
          )
        : switch (grain) {
            DashboardGrain.agents => (_sessionCounts(report), null),
            _ => (
              switch (_headlineSeries(report, grain).firstOrNull) {
                final series? =>
                  '${_seriesName(series)} '
                      '${series.measure.figure(series.latest!)}',
                null => _nothingYet(grain),
              },
              null,
            ),
          };
    return Text(
      state,
      style: DashboardText.detail.copyWith(color: color),
      textAlign: TextAlign.end,
    );
  }

  Widget _grainCard(DashboardReport report, DashboardGrain grain) {
    final List<MeasureSeries> headline = _headlineSeries(report, grain);
    return ECard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      onActivated: () => _showGrain(grain),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(grain.title, style: DashboardText.sectionTitle),
              ),
              Text('›', style: DashboardText.note),
            ],
          ),
          if (grain == DashboardGrain.agents)
            _figureRow('Working, waiting, stuck', _sessionCounts(report)),
          for (final series in headline)
            _figureRow(
              _seriesName(series),
              series.measure.figure(series.latest!),
              trend: MeasureSparkline(
                series: series,
                range: _range,
                now: clock.now(),
              ),
              color: series.isOverLimit ? EColors.warning : null,
            ),
          if (headline.isEmpty && grain != DashboardGrain.agents)
            Text(_nothingYet(grain), style: DashboardText.note),
        ],
      ),
    );
  }

  Widget _figureRow(String name, String figure, {Widget? trend, Color? color}) {
    return Row(
      children: [
        Expanded(child: Text(name, style: DashboardText.detail)),
        ?trend,
        SizedBox(
          width: 72,
          child: Text(
            figure,
            textAlign: TextAlign.end,
            style: DashboardText.figure.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  String _sessionCounts(DashboardReport report) =>
      '${report.sessionCount('working')} · ${report.sessionCount('waiting')} · '
      '${report.sessionCount('stuck')}';

  /// The two figures a grain leads with; for Apps, the app taking the most.
  List<MeasureSeries> _headlineSeries(
    DashboardReport report,
    DashboardGrain grain,
  ) {
    final List<MeasureSeries> kept = [
      for (final series in report.seriesOf(grain))
        if (series.latest != null) series,
    ];
    MeasureSeries? of(DashboardMeasure measure) => maxBy(
      kept.where((series) => series.measure == measure),
      (series) => series.latest!,
    );
    return [
      for (final measure in switch (grain) {
        DashboardGrain.tasks => const <DashboardMeasure>[],
        DashboardGrain.apps => const [
          DashboardMeasure.appStartup,
          DashboardMeasure.appMemory,
        ],
        DashboardGrain.agents => const [DashboardMeasure.tokensPerItem],
        DashboardGrain.factory => const [
          DashboardMeasure.messageToInstalled,
          DashboardMeasure.testTime,
        ],
        DashboardGrain.mac => const [
          DashboardMeasure.freeDisk,
          DashboardMeasure.memoryUsed,
        ],
      })
        ?of(measure),
    ];
  }

  String _seriesName(MeasureSeries series) => series.subject == null
      ? series.measure.title
      : '${series.subject} ${series.measure.title.toLowerCase()}';

  String _nothingYet(DashboardGrain grain) =>
      grain == DashboardGrain.tasks ? 'No journey runs yet' : 'No figures yet';

  void _showGrain(DashboardGrain grain) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DashboardGrainScreen(
          grain: grain,
          range: _range,
          dashboard: widget.dashboard,
          trigger: widget.trigger,
          onFeedbackSelected: widget.onFeedbackSelected,
        ),
      ),
    );
  }

  void _showDeploys() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeploysScreen(trigger: widget.trigger),
      ),
    );
  }

  Future<void> _showEvidence(DashboardAlert alert) async {
    switch (alert.evidence) {
      case AlertEvidence.feedback:
        widget.onFeedbackSelected(alert.feedbackId!);
      case AlertEvidence.deploys:
        _showDeploys();
      case AlertEvidence.backups:
        final watch = BackupWatch(trigger: widget.trigger)..start();
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                BackupStatusScreen(watch: watch, iconsByDatabaseName: const {}),
          ),
        );
        watch.dispose();
      case AlertEvidence.grain:
        _showGrain(alert.grain);
    }
  }
}

/// Day, Week or Month.
class const DashboardRangeControl({
  super.key,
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
