import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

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

  /// Null disables the action.
  required final VoidCallback? onActivated,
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
                minimumTargetSize: WorkbenchRowCell.minimumTargetOf(context),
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
                  height: math.max(
                    WorkbenchRowCell.heightFor(textScaler),
                    WorkbenchRowCell.minimumTargetOf(context),
                  ),
                  child: WorkbenchRowCell(
                    icon: action.icon,
                    accent: action.accent,
                    title: showsTitles ? action.title : null,
                    value: TextSpan(text: action.detail),
                    tooltip: '${action.title} · ${action.detail}',
                    onActivated: action.onActivated,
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
                  enabled: action.onActivated != null,
                  child: Text('${action.title} · ${action.detail}'),
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// The same actions on a phone, whose header has no room for them: a line of
/// equal cells of their own above the list, so none hides in a menu.
class const WorkbenchActionLine({
  required final List<WorkbenchListAction> actions,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
    height: math.max(
      WorkbenchRowCell.twoLineHeightFor(MediaQuery.textScalerOf(context)),
      WorkbenchRowCell.minimumTargetOf(context),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: WorkbenchRowLayout.cellGap * 2,
      children: [
        for (final action in actions)
          Expanded(
            child: WorkbenchRowCell(
              icon: action.icon,
              accent: action.accent,
              title: action.title,
              value: TextSpan(text: action.detail),
              valueUnderTitle: true,
              tooltip: '${action.title} · ${action.detail}',
              onActivated: action.onActivated,
            ),
          ),
      ],
    ),
  );
}
