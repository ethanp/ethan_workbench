import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_line.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';

/// What got better since the last look: failed deploys that then succeeded,
/// then what shipped, with what has nothing to see folded away.
class const SinceYouLookedCard({
  super.key,

  /// Newest first.
  required final List<DashboardChange> changes,

  /// When the Dashboard was last looked at; null covers the past 24 hours.
  required final DateTime? mark,
  required final bool isCompact,
  required final VoidCallback onRepairSelected,
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatefulWidget {
  @override
  State<SinceYouLookedCard> createState() => _SinceYouLookedCardState();
}

class _SinceYouLookedCardState() extends State<SinceYouLookedCard> {
  static const _unmarked = Duration(hours: 24);

  /// Of what shipped with something to see, this many show before a press.
  static const _shownUnpressed = 6;

  bool _showsAll = false;
  bool _showsUnderTheHood = false;

  @override
  Widget build(BuildContext context) {
    final DateTime from = widget.mark ?? clock.now().subtract(_unmarked);
    final List<DashboardChange> news = [
      for (final change in widget.changes)
        if (change.isSince(from)) change,
    ];
    final List<DashboardChange> seen = [
      for (final change in news)
        if (!change.isRepair && !change.isUnderTheHood) change,
    ];
    final List<DashboardChange> underTheHood = [
      for (final change in news)
        if (change.isUnderTheHood) change,
    ];
    return ECard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(),
          if (news.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text('Nothing new.', style: DashboardText.note),
            ),
          for (final change in news)
            if (change.isRepair) _line(change),
          for (final change in _showsAll ? seen : seen.take(_shownUnpressed))
            _line(change),
          if (seen.length > _shownUnpressed)
            _fold(
              '${seen.length - _shownUnpressed} more',
              isOpen: _showsAll,
              onPressed: () => setState(() => _showsAll = !_showsAll),
            ),
          if (underTheHood.isNotEmpty) ...[
            _fold(
              '${underTheHood.length} under the hood',
              isOpen: _showsUnderTheHood,
              onPressed: () =>
                  setState(() => _showsUnderTheHood = !_showsUnderTheHood),
            ),
            if (_showsUnderTheHood)
              for (final change in underTheHood) _line(change),
          ],
        ],
      ),
    );
  }

  Widget _heading() {
    final DateTime? mark = widget.mark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              mark == null ? 'Past 24 hours' : 'Since ${_moment(mark)}',
              style: DashboardText.sectionTitle,
            ),
          ),
          if (mark != null) Text('you last looked', style: DashboardText.note),
        ],
      ),
    );
  }

  /// `10:40 AM` today, else with its day: `yesterday, 4:10 PM`.
  String _moment(DateTime at) {
    if (DateUtils.isSameDay(at, clock.now())) return at.clockTime();
    final String day = at.relativeDayOrDate;
    return '${day == 'Yesterday' ? 'yesterday' : day}, ${at.clockTime()}';
  }

  Widget _line(DashboardChange change) {
    if (change.isRepair) {
      return DashboardLine(
        icon: Icons.build_circle_rounded,
        color: EColors.success,
        label: 'Fixed',
        title: change.title,
        detail: [
          ?change.failure,
          'Failed ${_moment(change.failedAt!)}, '
              'installed ${_moment(change.at)}',
        ].join('. '),
        at: change.at,
        isCompact: widget.isCompact,
        onActivated: widget.onRepairSelected,
      );
    }
    return DashboardLine(
      icon: Icons.auto_awesome_rounded,
      color: EColors.accentGlow,
      label: 'New',
      title: change.title,
      at: change.at,
      isCompact: widget.isCompact,
      onActivated: () => widget.onFeedbackSelected(change.feedbackId!),
    );
  }

  Widget _fold(
    String caption, {
    required bool isOpen,
    required VoidCallback onPressed,
  }) {
    return InkWell(
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(
              isOpen ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
              size: DashboardLine.iconSize,
              color: EColors.textMuted,
            ),
            ELayout.hSpace.sm,
            Text(caption, style: DashboardText.note),
          ],
        ),
      ),
    );
  }
}
