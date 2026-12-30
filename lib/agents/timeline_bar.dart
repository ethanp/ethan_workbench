import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/inbox_style.dart';
import 'session_timeline.dart';

/// The time the board's bars share, ending now.
class const TimelineWindow({
  required final DateTime from,
  required final DateTime until,
}) {
  static const _shortest = Duration(minutes: 20);
  static const _longest = Duration(hours: 3);

  /// Back to when the longest-running of [timelines] began, but no further than
  /// three hours: a day-old session would squeeze today's into slivers.
  factory covering(
    Iterable<SessionTimeline> timelines, {
    required DateTime now,
  }) {
    var from = now.subtract(_shortest);
    final DateTime earliest = now.subtract(_longest);
    for (final timeline in timelines) {
      final DateTime? beganAt = timeline.beganAt;
      if (beganAt == null || !beganAt.isBefore(from)) continue;
      from = beganAt.isBefore(earliest) ? earliest : beganAt;
    }
    return TimelineWindow(from: from, until: now);
  }

  /// 0 at [from], 1 at [until].
  double fractionOf(DateTime moment) =>
      (moment.difference(from).inSeconds / until.difference(from).inSeconds)
          .clamp(0, 1)
          .toDouble();
}

/// Clock times along the top of the bars.
class const TimelineAxis({super.key, required final TimelineWindow window})
    extends StatelessWidget {
  static const _labelWidth = 56.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: ELayout.typeSize(15),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final MaterialLocalizations localizations = MaterialLocalizations.of(
          context,
        );
        final int count = max(2, constraints.maxWidth ~/ 130);
        final Duration step = window.until.difference(window.from) ~/ count;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (var index = 0; index <= count; index++)
              Positioned(
                left: (constraints.maxWidth - _labelWidth) * index / count,
                width: _labelWidth,
                child: Text(
                  index == count
                      ? 'now'
                      : localizations.formatTimeOfDay(
                          TimeOfDay.fromDateTime(window.from.add(step * index)),
                        ),
                  textAlign: index == 0
                      ? TextAlign.left
                      : index == count
                      ? TextAlign.right
                      : TextAlign.center,
                  style: InboxText.sectionLabel,
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// One session's stretches of time, each where it happened in [window]. A
/// stretch too short to see keeps a sliver's width, after the one before it.
class const TimelineBar({
  super.key,
  required final SessionTimeline timeline,
  required final TimelineWindow window,
}) extends StatelessWidget {
  static const _narrowest = 22.0;

  /// What it is doing now is worth reading however briefly it has been at it.
  static double _narrowestOf(TimelineStretchKind kind) => switch (kind) {
    TimelineStretchKind.currentStep => 116,
    TimelineStretchKind.needsYou => 52,
    TimelineStretchKind.doneStep || TimelineStretchKind.installed => _narrowest,
  };
  static const _gap = 2.0;
  static const _narrowestLabelled = 40.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: ELayout.typeSize(24),
    child: LayoutBuilder(
      builder: (context, constraints) {
        // Those that ended before the window are told in words beside it.
        final List<TimelineStretch> shown = [
          for (final stretch in timeline.stretches)
            if (!stretch.to.isBefore(window.from)) stretch,
        ];
        final double width = constraints.maxWidth;
        final lefts = <double>[];
        final widths = <double>[];
        var reached = 0.0;
        for (final stretch in shown) {
          final double left = max(
            window.fractionOf(stretch.from) * width,
            reached,
          );
          final double stretchWidth = max(
            window.fractionOf(stretch.to) * width - left,
            _narrowestOf(stretch.kind),
          );
          lefts.add(left);
          widths.add(stretchWidth);
          reached = left + stretchWidth + _gap;
        }
        // Slivers pushed past now move back, taking room from those before.
        var limit = width;
        for (var index = shown.length - 1; index >= 0; index--) {
          final double right = min(lefts[index] + widths[index], limit);
          lefts[index] = max(
            0,
            min(lefts[index], right - _narrowestOf(shown[index].kind)),
          );
          widths[index] = max(0, right - lefts[index]);
          limit = lefts[index] - _gap;
        }
        return Stack(
          children: [
            for (final (index, stretch) in shown.indexed)
              Positioned(
                left: lefts[index],
                width: widths[index],
                top: 0,
                bottom: 0,
                child: _block(stretch, widths[index]),
              ),
          ],
        );
      },
    ),
  );

  Widget _block(TimelineStretch stretch, double width) {
    final int minutes = stretch.to.difference(stretch.from).inMinutes;
    return Tooltip(
      message: minutes < 1 ? stretch.label : '${stretch.label} · $minutes min',
      child: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: _colorOf(stretch.kind),
          borderRadius: const BorderRadius.all(Radius.circular(5)),
        ),
        child: width < _narrowestLabelled
            ? null
            : Text(
                stretch.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: InboxText.detail,
              ),
      ),
    );
  }

  static Color _colorOf(TimelineStretchKind kind) => switch (kind) {
    TimelineStretchKind.doneStep => EColors.surfaceRaised,
    TimelineStretchKind.currentStep => EColors.accentDeep,
    TimelineStretchKind.needsYou => EColors.warning.withValues(alpha: 0.45),
    TimelineStretchKind.installed => EColors.success.withValues(alpha: 0.22),
  };
}
