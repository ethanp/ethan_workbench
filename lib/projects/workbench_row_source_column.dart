import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../commit/uncommitted_change_counts.dart';
import '../commit/uncommitted_file_diff.dart';
import '../ui/widgets/e_action_cluster.dart';
import '../ui/workbench_action_accents.dart';

/// SOURCE column: Line age over Commit for the project's git repo.
class const WorkbenchRowSourceColumn({
  required final bool showLineAge,
  required final String lineAgeSubtitle,
  required final VoidCallback onLineAge,
  required final bool showCommit,
  required final UncommittedChangeCounts? uncommittedChanges,
  required final VoidCallback? onCommit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return EActionCluster(
      arrangement: EActionClusterArrangement.stacked,
      cells: [
        if (showLineAge)
          EActionClusterCell(
            icon: Icons.bar_chart_rounded,
            title: 'Line age',
            accent: WorkbenchActionAccents.lineAge,
            detail: lineAgeSubtitle,
            condensedLabel: lineAgeSubtitle,
            onActivated: onLineAge,
          ),
        if (showCommit) _commitCell(),
      ],
    );
  }

  EActionClusterCell _commitCell() {
    final UncommittedChangeCounts? counts = uncommittedChanges;
    final bool canCommit = counts != null && !counts.isClean;
    final String caption = counts?.caption ?? '…';
    return EActionClusterCell(
      icon: Icons.commit_rounded,
      title: 'Commit',
      detail: caption,
      styledDetail: counts != null && !counts.isClean && counts.hasLineEdits
          ? _addedAndRemovedLines(counts)
          : null,
      condensedLabel: caption,
      accent: WorkbenchActionAccents.commit,
      onActivated: canCommit ? onCommit : null,
    );
  }

  TextSpan _addedAndRemovedLines(UncommittedChangeCounts counts) {
    return TextSpan(
      children: [
        TextSpan(
          text: '+${counts.added.asCompactCount}',
          style: TextStyle(color: DiffLineKind.insertion.foreground),
        ),
        const TextSpan(text: ' / '),
        TextSpan(
          text: '-${counts.removed.asCompactCount}',
          style: TextStyle(color: DiffLineKind.deletion.foreground),
        ),
      ],
    );
  }
}
