import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_timeline.dart';
import 'inbox_style.dart';
import 'live_train.dart';
import 'shipping_progress.dart';
import 'time_strip.dart';

/// Where a piece of feedback's time went, whether the user's messages were
/// taken in and what it cost in tokens; while the factory has it, where it is.
class const HowItWentPanel({
  super.key,
  required final FeedbackTimeline timeline,

  /// Null unless the factory has the change.
  final ShippingProgress? shipping,
  final VoidCallback? onReleaseTrainSelected,
}) extends StatefulWidget {
  @override
  State<HowItWentPanel> createState() => _HowItWentPanelState();
}

class _HowItWentPanelState() extends State<HowItWentPanel> {
  /// What was tapped on the strip; with neither, the newest is shown.
  DateTime? _selectedStretchStart;
  int? _selectedMessageNumber;

  FeedbackTimeline get _timeline => widget.timeline;

  @override
  Widget build(BuildContext context) => InboxPanel(
    heading: 'How it went',
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: ESelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _headline(),
          if (_timeline.stretches.isNotEmpty) ...[
            ELayout.vSpace.sm,
            TimeStrip(
              timeline: _timeline,
              onStretchSelected: (stretch) => setState(() {
                _selectedStretchStart = stretch.start;
                _selectedMessageNumber = null;
              }),
              onMessageSelected: (entry) => setState(() {
                _selectedMessageNumber = entry.number;
                _selectedStretchStart = null;
              }),
            ),
            ELayout.vSpace.xs,
            _endTimes(),
            _legend(),
          ],
          if (widget.shipping case final shipping?) ...[
            ELayout.vSpace.sm,
            LiveTrain(
              shipping: shipping,
              onReleaseTrainSelected: widget.onReleaseTrainSelected,
            ),
          ],
          ?_detail(),
        ],
      ),
    ),
  );

  Widget _headline() {
    final Duration waitedForYou = _timeline.timeAs(TimeUse.waitingForYou);
    final List<int> unread = [
      for (final entry in _timeline.awaitingPickUp) entry.number,
    ];
    return Wrap(
      spacing: ELayout.spaceMd,
      children: [
        if (_timeline.workTime > Duration.zero)
          Text(
            '${_spelled(_timeline.workTime)} of work',
            style: InboxText.rowTitle,
          ),
        if (waitedForYou > Duration.zero)
          _waitTotal(TimeUse.waitingForYou, 'waiting for you'),
        // A session is usually on it within seconds, which says nothing.
        if (_timeline.timeAs(TimeUse.waitingForSession).inMinutes >= 1)
          _waitTotal(TimeUse.waitingForSession, 'waiting for a session'),
        if (_timeline.timeAs(TimeUse.waitingForTrain) > Duration.zero)
          _waitTotal(TimeUse.waitingForTrain, 'waiting for the train'),
        if (_timeline.timeAs(TimeUse.onTrain) > Duration.zero)
          _waitTotal(TimeUse.onTrain, 'on the train'),
        if (_timeline.tokens case final tokens?)
          Text(
            _timeline.countedSessionCount == _timeline.sessionCount
                ? tokens.totalCaption
                : '${tokens.totalCaption} in ${_timeline.countedSessionCount} '
                      'of ${_timeline.sessionCount} sessions',
            style: InboxText.meta,
          ),
        if (unread.isNotEmpty)
          Text(
            '${unread.join(', ')} ${unread.length == 1 ? 'is' : 'are'} '
            'still waiting',
            style: InboxText.rowTitle.copyWith(color: EColors.warning),
          ),
      ],
    );
  }

  Widget _waitTotal(TimeUse use, String words) => Text(
    '${_spelled(_timeline.timeAs(use))} $words',
    // The color of time with nothing on it is too dark to read as words.
    style: InboxText.rowTitle.copyWith(
      color: use == TimeUse.waitingForSession
          ? EColors.textSecondary
          : use.color,
    ),
  );

  /// With their days, when the strip runs over more than one.
  Widget _endTimes() {
    final DateTime start = _timeline.stretches.first.start.toLocal();
    final DateTime end = _timeline.stretches.last.end.toLocal();
    final bool isOneDay = DateUtils.isSameDay(start, end);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final moment in [start, end])
          Text(
            isOneDay
                ? moment.clockTime()
                : '${moment.relativeDayOrDate} ${moment.clockTime()}',
            style: InboxText.meta,
          ),
      ],
    );
  }

  Widget _legend() {
    final Set<TimeUse> present = {
      for (final stretch in _timeline.stretches) stretch.use,
    };
    return Wrap(
      spacing: ELayout.spaceMd,
      children: [
        for (final use in TimeUse.values)
          if (present.contains(use))
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 8, height: 8, color: use.color),
                ELayout.hSpace.xs,
                Flexible(child: Text(use.label, style: InboxText.meta)),
              ],
            ),
      ],
    );
  }

  /// The tapped message or stretch. With nothing tapped, what was said last,
  /// unless the factory has it and where it is says more.
  Widget? _detail() {
    final TimelineMessage? message = _timeline.messages
        .where((entry) => entry.number == _selectedMessageNumber)
        .firstOrNull;
    if (message != null) return _detailBox(_messageDetail(message));
    final TimeStretch? tapped = _timeline.stretches
        .where((stretch) => stretch.start == _selectedStretchStart)
        .firstOrNull;
    if (tapped == null && widget.shipping != null) return null;
    final TimeStretch? stretch = tapped ?? _timeline.stretches.lastOrNull;
    final said = _timeline.sentences
        .where((said) => tapped == null || !said.at.isAfter(tapped.end))
        .lastOrNull;
    if (tapped == null && said == null) return null;
    return _detailBox([
      if (tapped != null)
        Text(
          '${stretch!.start.clockTime(withSeconds: true)} · '
          '${stretch.use.label} · ${_spelled(stretch.length)}',
          style: InboxText.meta,
        ),
      if (said != null)
        // As it was said, until its summary is written.
        Text(
          '${said.at.clockTime(withSeconds: true)}  '
          '${said.summary ?? said.text}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: InboxText.detail,
        ),
    ]);
  }

  List<Widget> _messageDetail(TimelineMessage entry) {
    final DateTime? pickedUpAt = entry.message.pickedUpAt;
    final String pickUp = entry.message.isAwaitingPickUp
        ? 'still waiting'
        : pickedUpAt == null
        ? 'pick-up time not recorded'
        : 'picked up ${pickedUpAt.clockTime(withSeconds: true)}';
    return [
      Text(
        'Message ${entry.number} · sent '
        '${entry.message.at.clockTime(withSeconds: true)} · $pickUp',
        style: InboxText.meta,
      ),
      Text(
        entry.message.text.replaceAll('**', ''),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: InboxText.detail,
      ),
    ];
  }

  Widget _detailBox(List<Widget> lines) => Container(
    key: const ValueKey('how it went detail'),
    margin: const EdgeInsets.only(top: ELayout.spaceSm),
    padding: const EdgeInsets.symmetric(
      horizontal: ELayout.spaceMd,
      vertical: ELayout.spaceSm,
    ),
    decoration: const BoxDecoration(
      color: EColors.surfaceRaised,
      borderRadius: BorderRadius.all(Radius.circular(8)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: lines,
    ),
  );

  String _spelled(Duration length) {
    if (length.inMinutes < 1) return '<1 min';
    if (length.inHours < 1) return '${length.inMinutes} min';
    if (length.inDays < 1) {
      return '${length.inHours}h ${length.inMinutes % 60}m';
    }
    return '${length.inDays}d ${length.inHours % 24}h';
  }
}
