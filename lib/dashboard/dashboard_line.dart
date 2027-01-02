import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_style.dart';

/// One line of the Dashboard's lists: what kind of thing it is, what it says,
/// how long ago, and what opens it. The columns line up from list to list.
class const DashboardLine({
  super.key,
  required final IconData icon,
  required final Color color,
  required final String label,
  required final String title,
  required final bool isCompact,

  /// Null where there is nothing to open.
  required final VoidCallback? onActivated,

  /// The press at the line's end, [actionWidth] wide; null shows that the line
  /// opens.
  final Widget? action,
  final String? detail,
  final DateTime? at,
  final bool isMuted = false,
}) extends StatelessWidget {
  static const iconSize = 15.0;

  /// A [action] or the chevron in its place.
  static const actionWidth = 27.0;

  @override
  Widget build(BuildContext context) {
    final TextStyle name = isMuted
        ? DashboardText.name.copyWith(color: EColors.textMuted)
        : DashboardText.name;
    final TextStyle said = isMuted
        ? DashboardText.detail.copyWith(color: EColors.textMuted)
        : DashboardText.detail;
    final Widget firstLine = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: iconSize, color: color),
        ELayout.hSpace.sm,
        SizedBox(
          width: 72,
          child: Text(label, style: DashboardText.name.copyWith(color: color)),
        ),
        ELayout.hSpace.sm,
        Expanded(
          child: isCompact
              ? Text(title, style: name)
              : Text(detail == null ? title : '$title: $detail', style: said),
        ),
        ELayout.hSpace.sm,
        Text(at?.relativeTimeAgo() ?? '', style: DashboardText.note),
      ],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: InkWell(
            onTap: onActivated,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              // Where room is short the detail takes the whole width under its
              // line.
              child: isCompact && detail != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        firstLine,
                        Padding(
                          padding: const EdgeInsets.only(
                            left: iconSize + ELayout.spaceSm,
                            top: 1,
                          ),
                          child: Text(detail!, style: said),
                        ),
                      ],
                    )
                  : firstLine,
            ),
          ),
        ),
        action ??
            const SizedBox(
              width: actionWidth,
              child: Padding(
                padding: EdgeInsets.only(top: 5, left: 10),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: iconSize,
                  color: EColors.textMuted,
                ),
              ),
            ),
      ],
    );
  }
}
