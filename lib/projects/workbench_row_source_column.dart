import 'dart:math' as math;

import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../commit/uncommitted_change_counts.dart';
import '../commit/uncommitted_file_diff.dart';
import '../line_age/line_age_cache.dart';
import '../ui/workbench_action_accents.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_layout.dart';

/// What a SOURCE changes cell counts and opens.
enum WorkbenchSourceChangesScope({
  required final IconData icon,
  required final String title,
}) {
  /// The whole repo's uncommitted changes; opens Commit.
  repo(icon: Icons.commit_rounded, title: 'Commit'),

  /// One app's folder inside a repo group; opens its diff.
  appFolder(icon: Icons.difference_rounded, title: 'Diff'),
}

/// SOURCE: the uncommitted changes (`+12 / -3`), then the repo's Line age
/// under them. A repo group's app rows show their folder's diff and leave
/// Line age to the group's header.
class const WorkbenchRowSourceColumn({
  /// Null leaves the changes line blank: the folder is in no git repo.
  required final WorkbenchSourceChangesScope? changesScope,

  /// Null while not yet counted.
  required final UncommittedChangeCounts? changes,
  final VoidCallback? onChangesSelected,

  /// The repo's size (`10.8k`), or why there is none: `…` while counting,
  /// `no code`, `failed`. Null leaves out the Line age line.
  required final String? lineAgeSubtitle,
  final VoidCallback? onLineAge,
}) {
  /// The column at [details]: sized for the widest title and caption either
  /// cell can show.
  static WorkbenchColumnWidths measure({
    required WorkbenchRowDetails details,
    required TextScaler textScaler,
  }) {
    final bool showsTitles = details.shows(WorkbenchRowDetail.sourceTitles);
    final changesTitles = [
      if (showsTitles)
        ...WorkbenchSourceChangesScope.values.map((scope) => scope.title),
    ];
    final changesWidth = WorkbenchRowCell.widthFor(
      textScaler: textScaler,
      titles: changesTitles,
      values: [
        // Room for changes in the ten thousands. Reserving more would cost a
        // phone its deploy ages for a commit hardly ever seen.
        const UncommittedChangeCounts(
          added: 88800,
          removed: 88800,
          isClean: false,
        ).caption,
        const UncommittedChangeCounts(
          added: 0,
          removed: 0,
          isClean: false,
        ).caption,
        UncommittedChangeCounts.clean.caption,
      ],
    );
    final ageWidth = WorkbenchRowCell.widthFor(
      textScaler: textScaler,
      titles: [if (showsTitles) _lineAgeTitle],
      values: [
        888800000.asCompactCount,
        LineAgeCache.noCodeCaption,
        LineAgeCache.failedCaption,
      ],
    );
    return WorkbenchColumnWidths(
      width: math.max(changesWidth, ageWidth),
      titleWidth: WorkbenchRowCell.titleWidthFor(
        changesTitles,
        textScaler: textScaler,
      ),
    );
  }

  static const _lineAgeTitle = 'Line age';

  List<Widget?> cells(WorkbenchRowLayout layout) {
    final bool showsTitles = layout.details.shows(
      WorkbenchRowDetail.sourceTitles,
    );
    final double? titleWidth = layout.titleWidthIn(WorkbenchColumn.source);
    final String? lineAge = lineAgeSubtitle;
    return [
      _changesCell(showsTitle: showsTitles, titleWidth: titleWidth),
      if (lineAge != null)
        WorkbenchRowCell(
          icon: Icons.bar_chart_rounded,
          accent: WorkbenchActionAccents.lineAge,
          title: showsTitles ? _lineAgeTitle : null,
          value: TextSpan(text: lineAge),
          tooltip: '$_lineAgeTitle · $lineAge',
          onActivated: onLineAge,
        ),
    ];
  }

  /// `+12 / -3` in diff colors; disabled while unknown or clean.
  Widget? _changesCell({
    required bool showsTitle,
    required double? titleWidth,
  }) {
    final WorkbenchSourceChangesScope? scope = changesScope;
    if (scope == null) return null;
    final UncommittedChangeCounts? counts = changes;
    final String caption = counts?.caption ?? '…';
    final bool hasChanges = counts != null && !counts.isClean;
    return WorkbenchRowCell(
      icon: scope.icon,
      accent: WorkbenchActionAccents.commit,
      title: showsTitle ? scope.title : null,
      titleWidth: titleWidth,
      value: hasChanges && counts.hasLineEdits
          ? _addedAndRemovedLines(counts)
          : TextSpan(text: caption),
      tooltip: '${scope.title} · $caption',
      onActivated: hasChanges ? onChangesSelected : null,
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
