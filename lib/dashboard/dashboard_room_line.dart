import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_line.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';

/// Whether the factory has room for more work, or the one thing holding it,
/// with the figures that rests on.
class const DashboardRoomLine({
  super.key,
  required final DashboardRoom? room,
  required final bool isCompact,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color, String verdict) = switch (room) {
      null => (
        Icons.help_rounded,
        EColors.textMuted,
        'Room for more work is not known',
      ),
      DashboardRoom(holdup: null) => (
        Icons.check_circle_rounded,
        EColors.success,
        'Room for more work',
      ),
      DashboardRoom(:final holdup?) => (
        Icons.pause_circle_rounded,
        EColors.warning,
        'No room: $holdup',
      ),
    };
    final Widget said = Text(verdict, style: DashboardText.sectionTitle);
    final Widget figures = Text(
      room == null ? '' : _figures(room!),
      style: DashboardText.note,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: DashboardLine.iconSize, color: color),
          ),
          ELayout.hSpace.sm,
          Expanded(
            child: isCompact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 1,
                    children: [said, figures],
                  )
                : Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: ELayout.spaceSm,
                    children: [said, figures],
                  ),
          ),
        ],
      ),
    );
  }

  /// `1 of 3 bays · Claude 8% of 5 h, 12% of week · 52 GB free`.
  String _figures(DashboardRoom room) => [
    '${room.busyBays} of ${room.bayLimit} bays',
    if (room.claude case final claude?)
      'Claude ${claude.sessionUsed.round()}% of 5 h, '
          '${claude.weeklyUsed.round()}% of week',
    if (room.freeDiskGB case final free?) '${free.round()} GB free',
  ].join(' · ');
}
