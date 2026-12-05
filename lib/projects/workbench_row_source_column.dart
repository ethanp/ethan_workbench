import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../commit/uncommitted_change_counts.dart';
import '../commit/uncommitted_file_diff.dart';
import '../ui/widgets/workbench_action_cluster.dart';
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
    return WorkbenchActionCluster(
      arrangement: WorkbenchActionClusterArrangement.stacked,
      cells: [
        if (showLineAge)
          WorkbenchActionClusterCell(
            icon: Icons.bar_chart_rounded,
            title: 'Line age',
            accent: WorkbenchActionAccents.lineAge,
            detail: lineAgeSubtitle,
            condensedLabel: lineAgeSubtitle,
            onActivated: onLineAge,
          ),
        if (showCommit)
          _UncommittedChangesCell.of(
            uncommittedChanges,
            icon: Icons.commit_rounded,
            title: 'Commit',
            onActivated: onCommit,
          ),
      ],
    );
  }
}

/// SOURCE column for one app of a repo group: the uncommitted diff under the
/// app's own folder. Commit and Line age sit on the group header instead.
class const WorkbenchRowFolderDiffColumn({
  required final UncommittedChangeCounts? folderChanges,
  required final VoidCallback onShowFolderDiff,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return WorkbenchActionCluster(
      arrangement: WorkbenchActionClusterArrangement.stacked,
      cells: [
        _UncommittedChangesCell.of(
          folderChanges,
          icon: Icons.difference_rounded,
          title: 'Diff',
          onActivated: onShowFolderDiff,
        ),
      ],
    );
  }
}

abstract final class _UncommittedChangesCell() {
  /// `+12 / -3` in diff colors; disabled while counts are unknown or clean.
  static WorkbenchActionClusterCell of(
    UncommittedChangeCounts? counts, {
    required IconData icon,
    required String title,
    required VoidCallback? onActivated,
  }) {
    final String caption = counts?.caption ?? '…';
    final bool hasChanges = counts != null && !counts.isClean;
    return WorkbenchActionClusterCell(
      icon: icon,
      title: title,
      detail: caption,
      styledDetail: hasChanges && counts.hasLineEdits
          ? _addedAndRemovedLines(counts)
          : null,
      condensedLabel: caption,
      accent: WorkbenchActionAccents.commit,
      onActivated: hasChanges ? onActivated : null,
    );
  }

  static TextSpan _addedAndRemovedLines(UncommittedChangeCounts counts) {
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
