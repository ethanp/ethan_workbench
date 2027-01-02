import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../phone/mac_presence.dart';
import 'workbench_header_actions.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_layout.dart';
import 'workbench_verb_columns.dart';

/// Above a compact project list: which verb it lists, then that verb's
/// actions across every project.
class const WorkbenchVerbBar({
  required final List<WorkbenchVerb> verbs,
  required final WorkbenchVerb selected,
  required final ValueChanged<WorkbenchVerb> onSelected,
  required final List<WorkbenchListAction> actions,

  /// Counted on the Backups segment.
  required final int backupProblemCount,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final double listPadH = WorkbenchRowLayout.listPadH(compact: true);
    return Padding(
      padding: EdgeInsets.fromLTRB(listPadH, ELayout.spaceSm, listPadH, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ESegmentedControl(
            selectedIndex: verbs.indexOf(selected),
            onSelected: (index) => onSelected(verbs[index]),
            segments: [
              for (final verb in verbs)
                ESegment(
                  icon: verb.icon,
                  label: verb.label,
                  badge: verb == WorkbenchVerb.backups
                      ? ETabBadge(
                          count: backupProblemCount,
                          meaning: ETabBadgeMeaning.needsAttention,
                        )
                      : null,
                ),
            ],
          ),
          if (actions.isNotEmpty) ...[
            SizedBox(height: WorkbenchRowLayout.lineGap),
            Row(
              spacing: WorkbenchRowLayout.lineGap,
              children: [
                for (final action in actions)
                  Expanded(
                    child: action.needsMac && action.onActivated != null
                        ? NeedsMac(child: _actionButton(context, action))
                        : _actionButton(context, action),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _actionButton(BuildContext context, WorkbenchListAction action) {
    final bool enabled = action.onActivated != null;
    return FilledButton.icon(
      onPressed: action.onActivated,
      style: FilledButton.styleFrom(
        backgroundColor: action.accent.withValues(alpha: 0.15),
        foregroundColor: EColors.textPrimary,
        textStyle: EText.label.small.copyWith(fontWeight: FontWeight.w600),
        minimumSize: Size(
          0,
          WorkbenchRowCell.heightFor(MediaQuery.textScalerOf(context)) +
              ELayout.typeSize(4),
        ),
        padding: EdgeInsets.symmetric(horizontal: ELayout.typeSize(8)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ELayout.typeSize(6)),
        ),
      ),
      icon: Icon(
        action.icon,
        size: ELayout.typeSize(14),
        color: enabled ? action.accent : action.accent.withValues(alpha: 0.4),
      ),
      label: Text(
        action.buttonLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
