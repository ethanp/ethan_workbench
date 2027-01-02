import 'package:material_ui/material_ui.dart';

import '../phone/mac_presence.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_layout.dart';

/// An action across every project in the list (Deploy every changed
/// platform, the fleet's Line age).
class const WorkbenchListAction({
  required final IconData icon,
  required final String title,

  /// Muted count or size after the title (`4 changed`, `226.8k`).
  required final String detail,
  required final Color accent,

  /// The whole action in a few words, for a button that stands alone.
  required final String buttonLabel,

  /// Null disables the action.
  required final VoidCallback? onActivated,

  /// Whether the Mac carries it out, or shows what it opens.
  final bool needsMac = true,
});

/// The project list's actions in the screen header, drawn as the same cells the
/// rows use. Short of room they drop their titles, then fold into one menu.
///
/// Takes the header's spare width, so it must be a direct child of its row.
class const WorkbenchHeaderActions({
  required final List<WorkbenchListAction> actions,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Expanded(
    // Beside one short title, a row cell's text needs two thirds of the
    // header; at accessibility text sizes the title needs its half back.
    flex: actions.length > 1 || MediaQuery.textScalerOf(context).scale(1) < 1.5
        ? 2
        : 1,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final TextScaler textScaler = MediaQuery.textScalerOf(context);
        final double gap = WorkbenchRowLayout.cellGap * 2;
        for (final bool showsTitles in [true, false]) {
          final List<double> widths = [
            for (final action in actions)
              WorkbenchRowCell.widthFor(
                textScaler: textScaler,
                titles: [if (showsTitles) action.title],
                values: [action.detail],
              ),
          ];
          if (widths.reduce((sum, width) => sum + gap + width) >
              constraints.maxWidth) {
            continue;
          }
          return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: gap,
            children: [
              for (final (index, action) in actions.indexed)
                SizedBox(
                  width: widths[index],
                  height: WorkbenchRowCell.heightFor(textScaler),
                  child: WorkbenchRowCell(
                    icon: action.icon,
                    accent: action.accent,
                    title: showsTitles ? action.title : null,
                    value: TextSpan(text: action.detail),
                    tooltip: '${action.title} · ${action.detail}',
                    onActivated: action.onActivated,
                    needsMac: action.needsMac,
                  ),
                ),
            ],
          );
        }
        return Align(
          alignment: Alignment.centerRight,
          heightFactor: 1,
          child: PopupMenuButton<WorkbenchListAction>(
            tooltip: 'Project actions',
            onSelected: (action) => action.onActivated?.call(),
            itemBuilder: (context) => [
              for (final action in actions)
                PopupMenuItem(
                  value: action,
                  enabled:
                      action.onActivated != null &&
                      !(action.needsMac && MacPresence.isAway(context)),
                  child: Text('${action.title} · ${action.detail}'),
                ),
            ],
          ),
        );
      },
    ),
  );
}
