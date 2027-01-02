import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/feedback_before_after.dart';
import '../feedback/feedback_changes_dialog.dart';
import '../feedback/received_feedback.dart';
import '../projects/project_app_icon_tile.dart';
import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import 'factory_gantt_layout.dart';
import 'factory_gantt_popovers.dart';
import 'factory_gantt_threads.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'factory_timeline.dart';
import 'install_route.dart';
import 'install_route_names.dart';
import 'install_screen.dart';

/// The card [FactoryGantt] is drawn on, which also holds what stands in for it.
class const FactoryGanttCard({super.key, required final Widget child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      // Sideways as the cards around it, so that their titles line up.
      padding: const EdgeInsets.symmetric(
        horizontal: ELayout.spaceMd,
        vertical: ELayout.spaceLg,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF282A49), Color(0xFF1F2038)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: child,
    );
  }
}

/// A card with a lane per session bay over the past day, so idle capacity shows
/// as gaps, one for the release train and one per device installed on. Threads
/// run from a session to the train that carried it and on to each install.
/// Everything is colored by its app, and selecting it tells about it: a session
/// or a train on a card, an install by naming its route on the chart itself.
class const FactoryGantt({
  super.key,
  required final FactoryTimeline timeline,
  required final int bayLimit,
  required final PipelineStage? Function(String feedbackId) stageOf,
  required final FeedbackService service,
  required final SourceRepos sourceRepos,
  required final Future<List<WorkbenchProject>> Function() listProjects,
  required final ValueChanged<String> onFeedbackSelected,
  required final VoidCallback onReleaseTrainSelected,
  required final VoidCallback onDeploysSelected,
}) extends StatefulWidget {
  @override
  State<FactoryGantt> createState() => _FactoryGanttState();
}

class _FactoryGanttState() extends State<FactoryGantt> {
  static const _labelWidth = 56.0;
  static const _hourWidth = 260.0;
  static const _popoverWidth = 340.0;

  /// The most of the chart's view left to what is still to come as it opens, so
  /// that a narrow one shows what has happened.
  static const _mostShownAhead = 0.25;
  static const _barFill = Color(0xFF232540);
  static const _onBar = Color(0xFF15162A);
  static const _trainFill = Color(0xFFD5D8EE);

  /// What is not on the selected install's route.
  static const _fadedOpacity = 0.28;

  late final FeedbackBeforeAfters _beforeAfters = FeedbackBeforeAfters(
    widget.service,
  );

  /// By app, once sampled from its icon.
  final Map<String, Color> _tints = {};
  final Map<String, Uint8List> _sampledIcons = {};
  final Map<String, EPopoverController> _popovers = {};

  /// The key of the bar or mark whose popover is open.
  String? _selectedKey;

  /// The install whose route is named, never while a popover is open.
  String? _selectedInstallId;

  /// Made once the chart's width is known.
  ScrollController? _chartScroll;

  FactoryTimeline get _timeline => widget.timeline;

  @override
  void initState() {
    super.initState();
    _sampleTints();
  }

  @override
  void didUpdateWidget(FactoryGantt oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sampleTints();
  }

  @override
  void dispose() {
    _chartScroll?.dispose();
    super.dispose();
  }

  void _sampleTints() {
    for (final (app, icon) in _appIcons) {
      if (icon == null || identical(_sampledIcons[app], icon)) continue;
      _sampledIcons[app] = icon;
      unawaited(_sampleTint(app, icon));
    }
  }

  Future<void> _sampleTint(String app, Uint8List icon) async {
    final Color tint = await ProjectAppIconTile.titleColor(icon);
    if (mounted) setState(() => _tints[app] = tint);
  }

  Iterable<(String, Uint8List?)> get _appIcons => [
    for (final bar in [
      ..._timeline.bays.expand((bay) => bay),
      ..._timeline.trains,
    ])
      for (final item in bar.items) (item.app, item.iconPngBytes),
    for (final deploy in _timeline.deploys) (deploy.app, deploy.iconPngBytes),
  ];

  Color _tintOf(String app) => _tints[app] ?? EColors.textMuted;

  String _sessionKey(TimelineBar session, int bay) =>
      'session $bay ${session.startedAt.microsecondsSinceEpoch}';

  String _trainKey(TimelineBar train) =>
      'train ${train.startedAt.microsecondsSinceEpoch}';

  /// Null also once the selected install is no longer among those shown.
  InstallRoute? get _selectedRoute => switch (_timeline.deploys
      .where((deploy) => deploy.jobId == _selectedInstallId)
      .firstOrNull) {
    null => null,
    final deploy => _timeline.routeOf(deploy),
  };

  void _unselectInstall() => setState(() => _selectedInstallId = null);

  void _selectTrain(TimelineBar train) {
    setState(() {
      _selectedInstallId = null;
      _selectedKey = _trainKey(train);
    });
    _popovers[_trainKey(train)]!.show();
  }

  void _showInstallScreen(TimelineDeploy deploy) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InstallScreen(
            deploy: deploy,
            timeline: _timeline,
            bayLimit: widget.bayLimit,
            tintOf: _tintOf,
            beforeAfterOf: _beforeAfters.of,
            onFeedbackSelected: widget.onFeedbackSelected,
            onDeploysSelected: widget.onDeploysSelected,
          ),
        ),
      ),
    );
  }

  /// Puts the popover away first, so that it does not stay over what opens.
  void _leavePopover(VoidCallback open) {
    _popovers[_selectedKey]?.hide();
    setState(() => _selectedKey = null);
    open();
  }

  GanttPopoverLinks get _links => GanttPopoverLinks(
    tintOf: _tintOf,
    stageOf: widget.stageOf,
    beforeAfterOf: _beforeAfters.of,
    onFeedbackSelected: (item) =>
        _leavePopover(() => widget.onFeedbackSelected(item.id)),
    onChangesSelected: (item) => _leavePopover(() => _showChanges(item)),
    onPicturesSelected: (beforeAfter) => _leavePopover(
      () => unawaited(
        showFeedbackBeforeAfterDialog(context, beforeAfter: beforeAfter),
      ),
    ),
    onReleaseTrainSelected: () => _leavePopover(widget.onReleaseTrainSelected),
  );

  void _showChanges(ReceivedFeedback item) {
    unawaited(
      showFeedbackChangesDialog(
        context,
        feedbackId: item.id,
        changeCounts: item.changeCounts!,
        service: widget.service,
        sourceRepos: widget.sourceRepos,
        listProjects: widget.listProjects,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final InstallRoute? route = _selectedRoute;
    return FactoryGanttCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ELayout.spaceSm,
        children: [
          _heading(),
          LayoutBuilder(
            builder: (context, constraints) =>
                _chart(max(0, constraints.maxWidth - _labelWidth), route),
          ),
          Text(
            route != null
                ? _captionOf(route)
                : '${_counted(_timeline.sessionCount, 'session')} and '
                      '${_counted(_timeline.trains.length, 'release train')} in the past '
                      '24 hours · threads run from a session to its train and on to each '
                      'install · select any of them',
            style: FactoryText.note,
          ),
        ],
      ),
    );
  }

  static String _captionOf(InstallRoute route) {
    final String cameOn = route.trains.isEmpty
        ? 'no release train on record'
        : '${_counted(route.itemCount, 'feedback item')}, on the '
              '${route.trains.map((train) => FactoryPipeline.clock(train.train.startedAt)).join(' and ')} '
              'train${route.trains.length == 1 ? '' : 's'}';
    return '${route.deploy.name}: $cameOn · select a name to open it, or '
        'anywhere else on the chart to show everything';
  }

  static String _counted(int count, String thing) =>
      '$count $thing${count == 1 ? '' : 's'}';

  Widget _heading() {
    final List<String> apps = {for (final (app, _) in _appIcons) app}.toList()
      ..sort();
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: ELayout.spaceMd,
      runSpacing: ELayout.spaceXs,
      children: [
        Text('What each session bay did', style: FactoryText.sectionTitle),
        Wrap(
          spacing: ELayout.spaceMd,
          runSpacing: ELayout.spaceXs,
          children: [
            for (final app in apps)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: ELayout.spaceXs,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: _tintOf(app),
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: 9),
                  ),
                  Text(app.capitalize, style: FactoryText.note),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _chart(double available, InstallRoute? route) {
    final layout = FactoryGanttLayout(
      timeline: _timeline,
      width: max(
        available,
        _hourWidth * _timeline.to.difference(_timeline.from).inMinutes / 60,
      ),
    );
    // The chart is scrolled from its right end.
    _chartScroll ??= ScrollController(
      initialScrollOffset: max(
        0,
        layout.width - layout.x(_timeline.now) - available * _mostShownAhead,
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _laneLabels(layout),
        Expanded(
          child: Stack(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                controller: _chartScroll,
                // Opens on now, toward the right.
                reverse: true,
                child: SizedBox(
                  width: layout.width,
                  height: layout.height,
                  child: Stack(
                    children: [
                      ..._laneTracks(layout),
                      ..._hours(layout),
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: route == null ? null : _unselectInstall,
                          child: CustomPaint(
                            painter: GanttThreadPainter(
                              threads: _threads(layout, route),
                              isSomethingSelected:
                                  _selectedKey != null || route != null,
                            ),
                          ),
                        ),
                      ),
                      ..._sessions(layout, route),
                      ..._trains(layout, route),
                      ..._deploys(layout, route),
                    ],
                  ),
                ),
              ),
              if (route != null)
                Positioned.fill(
                  child: InstallRouteNames(
                    route: route,
                    layout: layout,
                    chartScroll: _chartScroll!,
                    tintOf: _tintOf,
                    onFeedbackSelected: (item) =>
                        widget.onFeedbackSelected(item.id),
                    onTrainSelected: _selectTrain,
                    onInstallSelected: () => _showInstallScreen(route.deploy),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _laneLabels(FactoryGanttLayout layout) {
    Widget label(String name, {required double top, required double height}) =>
        Positioned(
          top: top,
          height: height,
          left: 0,
          child: Center(child: Text(name, style: FactoryText.note)),
        );
    return SizedBox(
      width: _labelWidth,
      height: layout.height,
      child: Stack(
        children: [
          for (var bay = 0; bay < _timeline.bays.length; bay++)
            label(
              bay < widget.bayLimit
                  ? 'Bay ${bay + 1}'
                  : 'Over ${widget.bayLimit}',
              top: layout.bayTop(bay),
              height: FactoryGanttLayout.bayLaneHeight,
            ),
          label(
            'Train',
            top: layout.trainTop,
            height: FactoryGanttLayout.trainLaneHeight,
          ),
          for (final platform in layout.platforms)
            label(
              platform.deployTargetLabel,
              top: layout.deviceLaneTop(platform),
              height: layout.deviceLaneHeight(platform),
            ),
        ],
      ),
    );
  }

  List<Widget> _laneTracks(FactoryGanttLayout layout) {
    Widget track(double top, double height) => Positioned(
      left: 0,
      right: 0,
      top: top,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(18),
        ),
      ),
    );
    return [
      for (var bay = 0; bay < _timeline.bays.length; bay++)
        track(layout.bayTop(bay) + 2, FactoryGanttLayout.bayLaneHeight - 4),
      track(layout.trainTop, FactoryGanttLayout.trainLaneHeight),
      for (final platform in layout.platforms)
        track(
          layout.deviceLaneTop(platform),
          layout.deviceLaneHeight(platform),
        ),
    ];
  }

  List<Widget> _hours(FactoryGanttLayout layout) {
    final double nowX = layout.x(_timeline.now);
    return [
      for (
        DateTime hour = _timeline.from;
        hour.isBefore(_timeline.to);
        hour = hour.add(const Duration(hours: 1))
      ) ...[
        Positioned(
          left: layout.x(hour),
          top: FactoryGanttLayout.axisHeight,
          bottom: 0,
          width: 1,
          child: const ColoredBox(color: Color(0x14FFFFFF)),
        ),
        // The word for now takes the place of an hour it covers.
        if ((layout.x(hour) - nowX).abs() > 46)
          Positioned(
            left: layout.x(hour) + 3,
            top: 0,
            child: Text(
              DateFormat('h a').format(hour),
              style: FactoryText.note,
            ),
          ),
      ],
      Positioned(
        left: max(0, nowX - 24),
        top: 0,
        child: Text(
          'now',
          style: FactoryText.note.copyWith(color: EColors.danger),
        ),
      ),
      Positioned(
        left: nowX - 0.75,
        top: FactoryGanttLayout.axisHeight,
        bottom: 0,
        width: 1.5,
        child: const ColoredBox(color: EColors.danger),
      ),
    ];
  }

  List<GanttThread> _threads(FactoryGanttLayout layout, InstallRoute? route) {
    final List<GanttThread> threads = [];
    for (final train in _timeline.trains) {
      final Rect trainRect = layout.trainRect(train);
      final bool isTrainSelected = _selectedKey == _trainKey(train);
      for (final carried in _timeline.sessionsCarriedBy(train)) {
        final Rect sessionRect = layout.sessionRect(
          carried.session,
          carried.bay,
        );
        final String app = carried.session.items.firstWhere(train.carries).app;
        threads.add(
          GanttThread(
            from: Offset(
              sessionRect.right - min(15, sessionRect.width / 2),
              sessionRect.bottom,
            ),
            to: Offset(
              trainRect.left + min(14, trainRect.width / 2),
              trainRect.top,
            ),
            color: _tintOf(app),
            isLit:
                isTrainSelected ||
                _selectedKey == _sessionKey(carried.session, carried.bay) ||
                (route != null &&
                    route.passes(train) &&
                    route.passes(carried.session)),
          ),
        );
      }
      for (final deploy in _timeline.deploysOf(train)) {
        final Rect mark = layout.deployRects[deploy.jobId]!;
        threads.add(
          GanttThread(
            from: Offset(
              trainRect.right - min(8, trainRect.width / 2),
              trainRect.bottom,
            ),
            to: mark.topCenter,
            color: _tintOf(deploy.app),
            isLit:
                isTrainSelected ||
                route?.deploy == deploy ||
                _isSelectedSessionAboard(train, app: deploy.app),
          ),
        );
      }
    }
    return threads;
  }

  bool _isSelectedSessionAboard(TimelineBar train, {required String app}) =>
      _timeline
          .sessionsCarriedBy(train)
          .any(
            (carried) =>
                _selectedKey == _sessionKey(carried.session, carried.bay) &&
                carried.session.items.any(
                  (item) => item.app == app && train.carries(item),
                ),
          );

  /// [bar] drawn at [rect], opening [panel] over the chart when selected.
  Widget _selectable({
    required String key,
    required Rect rect,
    required String tooltip,
    required Widget panel,
    required Widget bar,
    required bool isFaded,
  }) {
    final EPopoverController controller = _popovers[key] ??=
        EPopoverController();
    return Positioned.fromRect(
      key: ValueKey(key),
      rect: rect,
      child: EPopover(
        controller: controller,
        width: _popoverWidth,
        triggerPaintsActive: true,
        panel: panel,
        onDismissed: () => setState(() => _selectedKey = null),
        trigger: (open, toggle) => Tooltip(
          message: open ? '' : tooltip,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() {
                  _selectedInstallId = null;
                  _selectedKey = open ? null : key;
                });
                toggle();
              },
              child: _fadedIf(isFaded, bar),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _fadedIf(bool isFaded, Widget child) =>
      Opacity(opacity: isFaded ? _fadedOpacity : 1, child: child);

  List<Widget> _sessions(FactoryGanttLayout layout, InstallRoute? route) => [
    for (final (bay, sessions) in _timeline.bays.indexed)
      for (final session in sessions) ...[
        if (session.drawnUntil.isAfter(session.until))
          _stillToCome(layout, session, bay, isFaded: route != null),
        _selectable(
          key: _sessionKey(session, bay),
          rect: layout.sessionRect(session, bay),
          tooltip: session.items
              .map((item) => '${item.app.capitalize}: ${item.title}')
              .join('\n'),
          panel: SessionPopover(session: session, links: _links),
          bar: _sessionCapsule(
            session,
            isSelected: _selectedKey == _sessionKey(session, bay),
          ),
          isFaded: route != null && !route.passes(session),
        ),
      ],
  ];

  Widget _stillToCome(
    FactoryGanttLayout layout,
    TimelineBar session,
    int bay, {
    required bool isFaded,
  }) {
    final Rect solid = layout.sessionRect(session, bay);
    final Color tint = session.items.isEmpty
        ? EColors.textMuted
        : _tintOf(session.items.first.app);
    return Positioned(
      left: solid.left,
      top: solid.top,
      height: solid.height,
      width: layout.x(session.drawnUntil) - solid.left,
      child: _fadedIf(
        isFaded,
        DecoratedBox(
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.12),
            border: Border.all(color: tint.withValues(alpha: 0.6)),
            borderRadius: BorderRadius.circular(solid.height / 2),
          ),
        ),
      ),
    );
  }

  Widget _sessionCapsule(TimelineBar session, {required bool isSelected}) {
    final TimelineItem? first = session.items.firstOrNull;
    final Color tint = first == null ? EColors.textMuted : _tintOf(first.app);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.lerp(_barFill, tint, isSelected ? 1 : 0.8),
        borderRadius: BorderRadius.circular(FactoryGanttLayout.barHeight / 2),
        border: isSelected
            ? Border.all(color: Colors.white, width: 2)
            : session.isOngoing
            ? Border.all(color: Colors.white70)
            : null,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 24) return const SizedBox.expand();
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              spacing: 5,
              children: [
                ProjectAppIconTile(
                  iconPngBytes: first?.iconPngBytes,
                  size: min(20, constraints.maxWidth - 4),
                ),
                if (constraints.maxWidth >= 60)
                  Expanded(
                    child: Text(
                      session.title,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: FactoryText.changeTitle.copyWith(
                        fontSize: 11.5,
                        color: _onBar,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _trains(FactoryGanttLayout layout, InstallRoute? route) => [
    for (final train in _timeline.trains)
      _selectable(
        key: _trainKey(train),
        rect: layout.trainRect(train),
        tooltip: [
          '${FactoryPipeline.clock(train.startedAt)} train',
          for (final item in train.items)
            '${item.app.capitalize}: ${item.title}',
        ].join('\n'),
        panel: TrainPopover(
          train: train,
          deploys: _timeline.deploysOf(train),
          links: _links,
        ),
        bar: _trainCapsule(train, isSelected: _selectedKey == _trainKey(train)),
        isFaded: route != null && !route.passes(train),
      ),
  ];

  /// Faint when what it carried is not known.
  Widget _trainCapsule(TimelineBar train, {required bool isSelected}) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: _trainFill.withValues(alpha: train.items.isEmpty ? 0.35 : 1),
          borderRadius: BorderRadius.circular(13),
          border: isSelected
              ? Border.all(color: Colors.white, width: 2)
              : train.isOngoing
              ? Border.all(color: EColors.warning, width: 2)
              : null,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 22
              ? const SizedBox.expand()
              : const Center(child: Icon(Icons.train, size: 14, color: _onBar)),
        ),
      );

  List<Widget> _deploys(FactoryGanttLayout layout, InstallRoute? route) => [
    for (final deploy in _timeline.deploys)
      Positioned.fromRect(
        key: ValueKey('deploy ${deploy.jobId}'),
        rect: layout.deployRects[deploy.jobId]!,
        child: Tooltip(
          message: '${deploy.name}: ${deploy.status.pillLabel}',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(
                () => _selectedInstallId = route?.deploy == deploy
                    ? null
                    : deploy.jobId,
              ),
              child: _fadedIf(
                route != null && route.deploy != deploy,
                _deployMark(deploy, isSelected: route?.deploy == deploy),
              ),
            ),
          ),
        ),
      ),
  ];

  Widget _deployMark(TimelineDeploy deploy, {required bool isSelected}) =>
      Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _barFill,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: isSelected ? Colors.white : deploy.status.markColor,
            width: 2,
          ),
        ),
        child: ProjectAppIconTile(iconPngBytes: deploy.iconPngBytes, size: 16),
      );
}
