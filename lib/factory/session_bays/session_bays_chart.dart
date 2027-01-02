import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../deploy/deploy_platform.dart';
import '../../projects/project_app_icon_tile.dart';
import '../factory_pipeline.dart';
import '../factory_style.dart';
import '../factory_timeline.dart';
import '../timeline_popovers.dart';
import 'session_bays_layout.dart';

/// Every session, release train and install in a stretch short enough to tell
/// them apart. Selecting one tells about it.
class const SessionBaysChart({
  super.key,
  required final FactoryTimeline timeline,
  required final SessionBaysLayout layout,
  required final TimelinePopoverLinks links,
  required final ValueChanged<TimelineDeploy> onInstallSelected,
}) extends StatefulWidget {
  @override
  State<SessionBaysChart> createState() => _SessionBaysChartState();
}

class _SessionBaysChartState() extends State<SessionBaysChart> {
  static const _popoverWidth = 340.0;
  static const _barFill = Color(0xFF232540);
  static const _onBar = Color(0xFF15162A);
  static const _trainFill = Color(0xFFD5D8EE);
  static const _installMark = 24.0;

  /// Shorter than this a bar is hard to see and to select.
  static const _shortestBar = 6.0;

  final Map<String, EPopoverController> _popovers = {};

  /// The key of the bar or mark whose popover is open.
  String? _selectedKey;

  SessionBaysLayout get _layout => widget.layout;

  /// Puts the popover away first, so that it does not stay over what opens.
  void _leavePopover(VoidCallback open) {
    _popovers[_selectedKey]?.hide();
    setState(() => _selectedKey = null);
    open();
  }

  TimelinePopoverLinks get _links => TimelinePopoverLinks(
    tintOf: widget.links.tintOf,
    stageOf: widget.links.stageOf,
    beforeAfterOf: widget.links.beforeAfterOf,
    onFeedbackSelected: (item) =>
        _leavePopover(() => widget.links.onFeedbackSelected(item)),
    onChangesSelected: (item) =>
        _leavePopover(() => widget.links.onChangesSelected(item)),
    onPicturesSelected: (beforeAfter) =>
        _leavePopover(() => widget.links.onPicturesSelected(beforeAfter)),
    onReleaseTrainSelected: () =>
        _leavePopover(widget.links.onReleaseTrainSelected),
  );

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ..._times(),
        for (final (bay, sessions) in widget.timeline.bays.indexed)
          for (final session in sessions)
            if (_layout.range.touches(session.startedAt, session.until))
              _session(session, bay),
        for (final train in widget.timeline.trains)
          if (_layout.range.touches(train.startedAt, train.until))
            _train(train),
        for (final platform in DeployPlatform.targetOrder)
          for (final installs in _installsSharingAMark(platform))
            _installs(installs),
      ],
    );
  }

  List<Widget> _times() {
    final Duration step =
        [
          const Duration(minutes: 15),
          const Duration(minutes: 30),
          for (final hours in [1, 2, 3, 6]) Duration(hours: hours),
        ].firstWhere(
          (step) =>
              _layout.height *
                  step.inMinutes /
                  max(1, _layout.range.length.inMinutes) >=
              34,
          orElse: () => const Duration(hours: 12),
        );
    final DateTime from = _layout.range.from.toLocal();
    return [
      for (
        DateTime time = DateTime(from.year, from.month, from.day);
        time.isBefore(_layout.range.to);
        // By the clock, so that the hours stay whole past a time change.
        time = DateTime(
          time.year,
          time.month,
          time.day,
          time.hour,
          time.minute + step.inMinutes,
        )
      )
        if (!time.isBefore(from)) ...[
          Positioned(
            left: SessionBaysLayout.timesWidth,
            width: _layout.lanesRight - SessionBaysLayout.timesWidth,
            top: _layout.y(time),
            height: 1,
            child: const ColoredBox(color: Color(0x14FFFFFF)),
          ),
          // The word for the newest end takes the place of a time it covers.
          if (_layout.y(time) > 24 && _layout.y(time) < _layout.height - 8)
            Positioned(
              left: 0,
              top: _layout.y(time) - 8,
              child: Text(
                _timeLabel(time, step),
                style: FactoryText.note.copyWith(
                  fontSize: 10,
                  color: time.hour + time.minute == 0
                      ? EColors.textPrimary
                      : null,
                ),
              ),
            ),
        ],
    ];
  }

  static String _timeLabel(DateTime time, Duration step) {
    if (time.hour + time.minute == 0) return DateFormat('EEE d').format(time);
    return DateFormat(step.inMinutes < 60 ? 'h:mm' : 'h a').format(time);
  }

  /// From [from] until [until] down [lane], within what shows.
  Rect _barRect(LaneSpan lane, DateTime from, DateTime until) {
    final double top = max(0, _layout.y(until));
    final double bottom = min(_layout.height, _layout.y(from) - 1);
    final double tall = max(_shortestBar, bottom - top);
    return Rect.fromLTWH(
      lane.left + 2,
      min(top, _layout.height - tall),
      lane.width - 4,
      tall,
    );
  }

  /// [bar] drawn at [rect], opening [panel] over the chart when selected.
  Widget _selectable({
    required String key,
    required Rect rect,
    required String tooltip,
    required Widget panel,
    required Widget bar,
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
                setState(() => _selectedKey = open ? null : key);
                toggle();
              },
              child: bar,
            ),
          ),
        ),
      ),
    );
  }

  Widget _session(TimelineBar session, int bay) {
    final String key =
        'session $bay ${session.startedAt.microsecondsSinceEpoch}';
    return _selectable(
      key: key,
      rect: _barRect(_layout.bay(bay), session.startedAt, session.until),
      tooltip: session.items
          .map((item) => '${item.app.capitalize}: ${item.title}')
          .join('\n'),
      panel: SessionPopover(session: session, links: _links),
      bar: _sessionBlock(session, isSelected: _selectedKey == key),
    );
  }

  Widget _sessionBlock(TimelineBar session, {required bool isSelected}) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.lerp(
          _barFill,
          widget.links.tintOf(session.app),
          isSelected ? 1 : 0.8,
        ),
        borderRadius: BorderRadius.circular(8),
        border: isSelected
            ? Border.all(color: Colors.white, width: 2)
            : session.isOngoing
            ? Border.all(color: Colors.white70)
            : null,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => _sessionName(
          session,
          Size(constraints.maxWidth, constraints.maxHeight),
          MediaQuery.textScalerOf(context),
        ),
      ),
    );
  }

  /// As much of the icon and the title as [room] holds: the title under the
  /// icon in a tall block, beside it in a short wide one, and alone in a short
  /// narrow one, where words would break beside it.
  Widget _sessionName(TimelineBar session, Size room, TextScaler textScaler) {
    const double inset = 3;
    const double iconSize = 16;
    const double narrowestName = 40;
    if (room.height < 12) return const SizedBox.expand();
    final icon = ProjectAppIconTile(
      iconPngBytes: session.items.firstOrNull?.iconPngBytes,
      size: min(iconSize, room.height - 2),
    );
    final TextStyle style = FactoryText.changeTitle.copyWith(
      fontSize: 9.5,
      height: 1.1,
      color: _onBar,
    );
    final double lineHeight = textScaler.scale(9.5) * 1.1;
    Widget name(double height) => Text(
      session.title,
      maxLines: max(1, height ~/ lineHeight),
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final double underIcon = room.height - iconSize - inset * 2 - 2;
    if (room.width >= narrowestName && underIcon >= lineHeight * 2) {
      return Padding(
        padding: const EdgeInsets.all(inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            icon,
            Flexible(child: name(underIcon)),
          ],
        ),
      );
    }
    const double narrowestBesideIcon = 64;
    final bool hasRoomBeside =
        room.width - iconSize - inset * 3 >= narrowestBesideIcon &&
        room.height >= lineHeight;
    if (!hasRoomBeside &&
        room.width >= narrowestName &&
        room.height >= lineHeight * 2) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: inset),
        child: Align(alignment: Alignment.centerLeft, child: name(room.height)),
      );
    }
    if (!hasRoomBeside && room.height >= iconSize * 2) {
      return Padding(
        padding: const EdgeInsets.all(inset),
        child: Align(alignment: Alignment.topCenter, child: icon),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: inset),
      child: Row(
        mainAxisAlignment: hasRoomBeside
            ? MainAxisAlignment.start
            : MainAxisAlignment.center,
        spacing: inset,
        children: [
          icon,
          if (hasRoomBeside) Expanded(child: name(room.height)),
        ],
      ),
    );
  }

  /// Faint when what it carried is not known.
  Widget _train(TimelineBar train) {
    final String key = 'train ${train.startedAt.microsecondsSinceEpoch}';
    final Rect rect = _barRect(_layout.train, train.startedAt, train.until);
    return _selectable(
      key: key,
      rect: rect,
      tooltip: [
        '${FactoryPipeline.clock(train.startedAt)} train',
        for (final item in train.items) '${item.app.capitalize}: ${item.title}',
      ].join('\n'),
      panel: TrainPopover(
        train: train,
        deploys: widget.timeline.deploysOf(train),
        links: _links,
      ),
      bar: DecoratedBox(
        decoration: BoxDecoration(
          color: _trainFill.withValues(alpha: train.items.isEmpty ? 0.35 : 1),
          borderRadius: BorderRadius.circular(min(8, rect.height / 2)),
          border: _selectedKey == key
              ? Border.all(color: Colors.white, width: 2)
              : train.isOngoing
              ? Border.all(color: EColors.warning, width: 2)
              : null,
        ),
        child: rect.height < 16
            ? const SizedBox.expand()
            : const Center(child: Icon(Icons.train, size: 14, color: _onBar)),
      ),
    );
  }

  double _markTop(TimelineDeploy install) =>
      (_layout.y(install.startedAt) - _installMark / 2).clamp(
        0,
        max(0, _layout.height - _installMark),
      );

  /// Those shown on [platform], the latest first, each that would cover the
  /// mark above it gathered into that mark.
  List<List<TimelineDeploy>> _installsSharingAMark(DeployPlatform platform) {
    final List<List<TimelineDeploy>> marks = [];
    for (final install in widget.timeline.deploys.reversed) {
      if (install.platform != platform) continue;
      if (install.startedAt.isBefore(_layout.range.from) ||
          install.startedAt.isAfter(_layout.range.to)) {
        continue;
      }
      if (marks.isNotEmpty &&
          _markTop(install) < _markTop(marks.last.first) + _installMark) {
        marks.last.add(install);
      } else {
        marks.add([install]);
      }
    }
    return marks;
  }

  Widget _installs(List<TimelineDeploy> installs) {
    final TimelineDeploy latest = installs.first;
    final String key = 'install ${latest.jobId}';
    final rect = Rect.fromLTWH(
      _layout.device(latest.platform).left + 3,
      _markTop(latest),
      _installMark,
      _installMark,
    );
    if (installs.length > 1) {
      return _selectable(
        key: key,
        rect: rect,
        tooltip: '${installs.length} installs',
        panel: InstallsPopover(
          installs: installs,
          onInstallSelected: (install) =>
              _leavePopover(() => widget.onInstallSelected(install)),
        ),
        bar: _installMarkOf(installs, isSelected: _selectedKey == key),
      );
    }
    return Positioned.fromRect(
      key: ValueKey(key),
      rect: rect,
      child: Tooltip(
        message: '${latest.name}: ${latest.status.pillLabel}',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onInstallSelected(latest),
            child: _installMarkOf(installs, isSelected: false),
          ),
        ),
      ),
    );
  }

  /// Several show how many they are, and one that did not succeed before all.
  Widget _installMarkOf(
    List<TimelineDeploy> installs, {
    required bool isSelected,
  }) {
    final TimelineDeploy shown = installs.firstWhere(
      (install) => install.status.isFailed,
      orElse: () => installs.first,
    );
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _barFill,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isSelected ? Colors.white : shown.status.markColor,
          width: 1.6,
        ),
      ),
      child: installs.length == 1
          ? ProjectAppIconTile(iconPngBytes: shown.iconPngBytes, size: 16)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('${installs.length}', style: FactoryText.changeTitle),
            ),
    );
  }
}
