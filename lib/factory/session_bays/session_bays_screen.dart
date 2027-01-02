import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_identity.dart';
import '../../deploy/deploy_platform.dart';
import '../../deploy/deploy_queue.dart';
import '../../deploy/deploy_trigger.dart';
import '../../deploy/deploys_screen.dart';
import '../../feedback/feedback_before_after.dart';
import '../../feedback/feedback_changes_dialog.dart';
import '../../feedback/received_feedback.dart';
import '../../feedback/received_feedback_feed.dart';
import '../../projects/project_app_icon_tile.dart';
import '../factory_pipeline.dart';
import '../factory_style.dart';
import '../factory_timeline.dart';
import '../install_screen.dart';
import '../release_train_screen.dart';
import '../timeline_popovers.dart';
import 'bay_time_range.dart';
import 'session_bays_chart.dart';
import 'session_bays_layout.dart';
import 'session_bays_totals.dart';
import 'time_rail.dart';

const _log = ELogger('SessionBaysScreen');

/// What each session bay, the release train and the installs did, with time
/// running down from now. The quick ranges and the time rail set how much shows.
///
/// A read costs the Mac a couple of seconds of work, so it reads only while on
/// screen: when it comes on, every 5 minutes it stays, and when the rail
/// reaches back before what was read.
class const SessionBaysScreen({
  super.key,
  required final DeployTrigger trigger,
  required final ReceivedFeedbackFeed feedback,
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatefulWidget {
  @override
  State<SessionBaysScreen> createState() => _SessionBaysScreenState();
}

class _SessionBaysScreenState() extends State<SessionBaysScreen> {
  static const _betweenReads = Duration(minutes: 5);
  static const _headsHeight = 22.0;

  late final FeedbackBeforeAfters _beforeAfters = FeedbackBeforeAfters(
    widget.feedback.service,
  );

  FactoryPipeline? _pipeline;
  int _bayLimit = 0;

  /// How far back [_pipeline] was read.
  DateTime? _readSince;

  /// Whether the newest read failed.
  bool _isUnread = false;

  bool _isOnScreen = false;
  Timer? _poll;
  Future<void>? _ongoingRead;

  ShownTime _shownTime = QuickRange.hours12;

  /// What the rail covered as the drag under way began, null without one.
  BayTimeRange? _railHeld;

  /// How many bays have a lane. Lanes are not taken away during a drag, which
  /// would move what is under the finger.
  int _bayCount = 0;

  final Map<String, Uint8List> _sampledIcons = {};
  Map<String, Color> _tints = const {};

  /// Made anew with [_tints], so that what is painted with it knows to repaint.
  Color Function(String app) _tintOf = (_) => EColors.textMuted;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A screen under another runs no tickers.
    final bool isOnScreen = TickerMode.valuesOf(context).enabled;
    if (isOnScreen == _isOnScreen) return;
    _isOnScreen = isOnScreen;
    _poll?.cancel();
    if (!isOnScreen) return;
    _poll = Timer.periodic(_betweenReads, (_) {
      // Off while the window is minimized or hidden.
      if (SchedulerBinding.instance.framesEnabled) unawaited(_read());
    });
    unawaited(_read());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  BayTimeRange _limitsOf(FactoryTimeline timeline) {
    final DateTime latestStart = timeline.now.subtract(BayTimeRange.shortest);
    return BayTimeRange(
      from: timeline.earliest.isBefore(latestStart)
          ? timeline.earliest
          : latestStart,
      to: timeline.now,
    );
  }

  /// Where the rail begins. Before the first read nobody knows how far the
  /// record goes, so it is taken to go further.
  DateTime get _neededSince {
    final BayTimeRange limits = switch (_pipeline) {
      null => BayTimeRange(
        from: clock.now().subtract(const Duration(days: 365)),
        to: clock.now(),
      ),
      final pipeline => _limitsOf(pipeline.timeline),
    };
    return _shownTime.within(limits).railWithin(limits).from;
  }

  /// Reads again now, joining a read already under way.
  Future<void> _read() =>
      _ongoingRead ??= _readFrom(_neededSince).whenComplete(() {
        _ongoingRead = null;
        // The range may have been moved further back meanwhile.
        if (mounted && !_isUnread) _readFurtherBackIfNeeded();
      });

  void _readFurtherBackIfNeeded() {
    if (_readSince case final readSince?
        when _neededSince.isBefore(readSince)) {
      unawaited(_read());
    }
  }

  Future<void> _readFrom(DateTime since) async {
    try {
      final (report, timeline, history, agents, projects, queue, _) = await (
        widget.trigger.fetchFactoryReport(),
        widget.trigger.fetchFactoryTimeline(since: since),
        widget.trigger.listDeployHistory(),
        widget.trigger.fetchOpenAgents(),
        widget.trigger.listProjects(),
        widget.trigger.fetchDeployQueue(),
        widget.feedback.refresh(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _isUnread = false;
        _readSince = since;
        _bayLimit = report.feedbackSessionLimit;
        _pipeline = FactoryPipeline.from(
          timelineRecord: timeline,
          feedback: widget.feedback.received ?? const [],
          report: report,
          queue: DeployQueue(active: queue.active, waiting: queue.waiting),
          history: history,
          agents: agents.agents,
          projects: projects,
          now: clock.now(),
        );
      });
      _sampleTints(_pipeline!.timeline);
    } catch (error, stackTrace) {
      _log.warn('Could not read what the bays did', error, stackTrace);
      if (mounted) setState(() => _isUnread = true);
    }
  }

  void _sampleTints(FactoryTimeline timeline) {
    for (final (app, icon) in [
      for (final bar in [
        ...timeline.bays.expand((bay) => bay),
        ...timeline.trains,
      ])
        for (final item in bar.items) (item.app, item.iconPngBytes),
      for (final deploy in timeline.deploys) (deploy.app, deploy.iconPngBytes),
    ]) {
      if (icon == null || identical(_sampledIcons[app], icon)) continue;
      _sampledIcons[app] = icon;
      unawaited(_sampleTint(app, icon));
    }
  }

  Future<void> _sampleTint(String app, Uint8List icon) async {
    final Color tint = await ProjectAppIconTile.titleColor(icon);
    if (!mounted || _tints[app] == tint) return;
    setState(() {
      final Map<String, Color> tints = {..._tints, app: tint};
      _tints = tints;
      _tintOf = (app) => tints[app] ?? EColors.textMuted;
    });
  }

  void _show(ShownTime time) {
    setState(() => _shownTime = time);
    _readFurtherBackIfNeeded();
  }

  void _endDrag() {
    setState(() => _railHeld = null);
    _readFurtherBackIfNeeded();
  }

  void _push(Widget screen) {
    unawaited(
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final FactoryTimeline? timeline = _pipeline?.timeline;
    final BayTimeRange? limits = timeline == null ? null : _limitsOf(timeline);
    final BayTimeRange? shown = limits == null
        ? null
        : _shownTime.within(limits);
    return EScaffoldShell(
      contentMaxWidth: 980,
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'Session bays',
        actions: [if (shown != null) _counts(timeline!, shown)],
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ELayout.spaceSm,
            children: [
              _quickRanges(),
              Expanded(
                child: shown == null
                    ? _inPlaceOfChart(
                        _isUnread
                            ? 'Could not read what the bays did.'
                            : 'Reading what the bays did',
                      )
                    : timeline!.isEmpty
                    ? _inPlaceOfChart('No session, train or install on record.')
                    : _chartBesideRail(timeline, limits!, shown),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inPlaceOfChart(String message) => Center(
    child: ESelectionArea(child: Text(message, style: FactoryText.note)),
  );

  Widget _counts(FactoryTimeline timeline, BayTimeRange shown) {
    int countOf(Iterable<TimelineBar> bars) =>
        bars.where((bar) => shown.touches(bar.startedAt, bar.until)).length;
    String counted(int count, String thing) =>
        '$count $thing${count == 1 ? '' : 's'}';
    return Text(
      '${counted(countOf(timeline.bays.expand((bay) => bay)), 'session')}\n'
      '${counted(countOf(timeline.trains), 'train')}',
      textAlign: TextAlign.end,
      style: FactoryText.note,
    );
  }

  Widget _quickRanges() {
    return Row(
      children: [
        for (final range in QuickRange.values)
          Expanded(
            child: Semantics(
              button: true,
              selected: _shownTime == range,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _show(range),
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: _shownTime == range ? EColors.accentSoft : null,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    range.label,
                    style: FactoryText.changeTitle.copyWith(
                      color: _shownTime == range
                          ? EColors.accentGlow
                          : EColors.textMuted,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// What shows in words, and what is not as it should be.
  Widget _caption(FactoryTimeline timeline, BayTimeRange shown) {
    final bool isReadingBack = _neededSince.isBefore(_readSince!);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(shown.caption(now: timeline.now), style: FactoryText.changeTitle),
        if (_isUnread)
          Flexible(
            child: Text(
              'Could not read again. As of ${timeline.now.relativeTimeAgo()}',
              overflow: TextOverflow.ellipsis,
              style: FactoryText.note.copyWith(color: EColors.warning),
            ),
          )
        else if (isReadingBack && _railHeld == null)
          Text('Reading further back', style: FactoryText.note),
      ],
    );
  }

  Widget _chartBesideRail(
    FactoryTimeline timeline,
    BayTimeRange limits,
    BayTimeRange shown,
  ) {
    final BayTimeRange rail = _railHeld ?? shown.railWithin(limits);
    final int baysInUse =
        timeline.bays.lastIndexWhere(
          (sessions) => sessions.any(
            (session) => shown.touches(session.startedAt, session.until),
          ),
        ) +
        1;
    _bayCount = [
      1,
      _bayLimit,
      baysInUse,
      if (_railHeld != null) _bayCount,
    ].reduce(max);
    void beginDrag() => setState(() => _railHeld = rail);
    void showDragged(BayTimeRange range) =>
        setState(() => _shownTime = HandSetTime.of(range, now: timeline.now));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceXs,
      children: [
        _caption(timeline, shown),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ELayout.spaceSm,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final layout = SessionBaysLayout(
                      range: shown,
                      bayCount: _bayCount,
                      width: constraints.maxWidth,
                      height: max(0, constraints.maxHeight - _headsHeight),
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: _headsHeight, child: _heads(layout)),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragStart: (_) => beginDrag(),
                            onVerticalDragUpdate: (details) => showDragged(
                              _shownTime
                                  .within(limits)
                                  .shifted(
                                    layout.timeOver(details.delta.dy),
                                    limits: rail,
                                  ),
                            ),
                            onVerticalDragEnd: (_) => _endDrag(),
                            onVerticalDragCancel: _endDrag,
                            child: _lanes(timeline, layout),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              TimeRail(
                timeline: timeline,
                span: rail,
                shown: shown,
                bayLimit: max(1, _bayLimit),
                tintOf: _tintOf,
                onDragStarted: beginDrag,
                onRangeDragged: showDragged,
                onDragEnded: _endDrag,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _heads(SessionBaysLayout layout) {
    Widget head(LaneSpan lane, Widget child) => Positioned(
      left: lane.left,
      width: lane.width,
      top: 0,
      bottom: 4,
      child: Center(
        child: FittedBox(fit: BoxFit.scaleDown, child: child),
      ),
    );
    Widget icon(IconData icon, String name) => Tooltip(
      message: name,
      child: Icon(icon, size: 15, color: EColors.textMuted),
    );
    return Stack(
      children: [
        for (int bay = 0; bay < min(_bayLimit, layout.bayCount); bay++)
          head(
            layout.bay(bay),
            Text('Bay ${bay + 1}', style: FactoryText.note),
          ),
        if (layout.bayCount > _bayLimit)
          head(
            LaneSpan(
              left: layout.bay(_bayLimit).left,
              width:
                  layout.bay(layout.bayCount - 1).left +
                  layout.bayWidth -
                  layout.bay(_bayLimit).left,
            ),
            Tooltip(
              message: 'More sessions at once than the $_bayLimit bays',
              child: Text('Over $_bayLimit', style: FactoryText.note),
            ),
          ),
        head(layout.train, icon(Icons.train, 'Release train')),
        for (final platform in DeployPlatform.targetOrder)
          head(
            layout.device(platform),
            icon(
              platform.deviceIcon,
              'Installs on ${platform.deployTargetLabel}',
            ),
          ),
      ],
    );
  }

  Widget _lanes(FactoryTimeline timeline, SessionBaysLayout layout) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final lane in layout.lanes)
          Positioned(
            left: lane.left,
            width: lane.width,
            top: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.035),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        if (SessionBaysTotals.suits(layout.range))
          SessionBaysTotals(
            timeline: timeline,
            layout: layout,
            tintOf: _tintOf,
            onStretchSelected: (stretch) =>
                _show(HandSetTime.of(stretch, now: timeline.now)),
          )
        else
          SessionBaysChart(
            timeline: timeline,
            layout: layout,
            links: _popoverLinks,
            onInstallSelected: (install) => _push(
              InstallScreen(
                deploy: install,
                timeline: timeline,
                bayLimit: _bayLimit,
                tintOf: _tintOf,
                beforeAfterOf: _beforeAfters.of,
                onFeedbackSelected: widget.onFeedbackSelected,
                onDeploysSelected: _showDeploys,
              ),
            ),
          ),
        if (!layout.range.to.isBefore(timeline.now)) ...[
          Positioned(
            left: SessionBaysLayout.timesWidth,
            width: layout.lanesRight - SessionBaysLayout.timesWidth,
            top: 0,
            height: 1.5,
            child: const ColoredBox(color: EColors.danger),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: Text(
              'now',
              style: FactoryText.changeTitle.copyWith(
                fontSize: 11,
                color: EColors.danger,
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _showDeploys() => _push(DeploysScreen(trigger: widget.trigger));

  TimelinePopoverLinks get _popoverLinks => TimelinePopoverLinks(
    tintOf: _tintOf,
    stageOf: _pipeline!.stageOf,
    beforeAfterOf: _beforeAfters.of,
    onFeedbackSelected: (item) => widget.onFeedbackSelected(item.id),
    onChangesSelected: _showChanges,
    onPicturesSelected: (beforeAfter) => unawaited(
      showFeedbackBeforeAfterDialog(context, beforeAfter: beforeAfter),
    ),
    onReleaseTrainSelected: () => _push(
      ReleaseTrainScreen(
        boards: ValueNotifier(_pipeline!.trainBoard),
        statusUpdates: widget.trigger.statusUpdates,
      ),
    ),
  );

  void _showChanges(ReceivedFeedback item) {
    unawaited(
      showFeedbackChangesDialog(
        context,
        feedbackId: item.id,
        changeCounts: item.changeCounts!,
        service: widget.feedback.service,
        sourceRepos: widget.trigger.sourceRepos,
        listProjects: widget.trigger.listProjects,
      ),
    );
  }
}
