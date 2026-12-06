import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../commit/uncommitted_change_counts.dart';
import '../commit/uncommitted_file_diff.dart';
import '../ui/widgets/workbench_action_cluster.dart';
import '../ui/workbench_action_accents.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_layout.dart';

/// SOURCE column: Line age over Commit for the project's git repo. Shows the
/// row's [WorkbenchRowDetails]: the titles drop first, the values stay until
/// the column itself goes.
class const WorkbenchRowSourceColumn({
  required final bool showLineAge,
  required final String lineAgeSubtitle,
  required final VoidCallback onLineAge,
  required final bool showCommit,
  required final UncommittedChangeCounts? uncommittedChanges,
  required final VoidCallback? onCommit,
}) extends StatelessWidget {
  /// `Commit  +12.4k / -4.5k`, the widest titled value.
  static const _titledValueTextWidth = 150.0;

  /// `+12.4k / -4.5k` alone.
  static const _valueTextWidth = 104.0;

  /// The SOURCE slot's width at [details], for this column and a repo
  /// group's [WorkbenchRowFolderDiffColumn] alike. Zero hides it.
  static double widthShowing(
    WorkbenchRowDetails details, {
    required double textScale,
  }) {
    if (!details.shows(WorkbenchRowDetail.sourceColumn)) return 0;
    return WorkbenchActionCluster.widthForText(
      WorkbenchRowLayout.textWidth(
        details.shows(WorkbenchRowDetail.sourceTitles)
            ? _titledValueTextWidth
            : _valueTextWidth,
        textScale,
      ),
    ).ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final bool showsTitles = WorkbenchRowDetails.of(context)
        .shows(WorkbenchRowDetail.sourceTitles);
    return WorkbenchActionCluster(
      cells: [
        if (showLineAge)
          WorkbenchActionClusterCell(
            icon: Icons.bar_chart_rounded,
            title: showsTitles ? 'Line age' : null,
            tooltip: 'Line age · $lineAgeSubtitle',
            accent: WorkbenchActionAccents.lineAge,
            detail: lineAgeSubtitle,
            onActivated: onLineAge,
          ),
        if (showCommit)
          _UncommittedChangesCell.of(
            uncommittedChanges,
            icon: Icons.commit_rounded,
            title: 'Commit',
            showsTitle: showsTitles,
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
      cells: [
        _UncommittedChangesCell.of(
          folderChanges,
          icon: Icons.difference_rounded,
          title: 'Diff',
          showsTitle: WorkbenchRowDetails.of(context)
              .shows(WorkbenchRowDetail.sourceTitles),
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
    required bool showsTitle,
    required VoidCallback? onActivated,
  }) {
    final String caption = counts?.caption ?? '…';
    final bool hasChanges = counts != null && !counts.isClean;
    return WorkbenchActionClusterCell(
      icon: icon,
      title: showsTitle ? title : null,
      tooltip: '$title · $caption',
      detail: caption,
      styledDetail: hasChanges && counts.hasLineEdits
          ? _addedAndRemovedLines(counts)
          : null,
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
