import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../agents/unfinished_agents_note.dart';
import 'project_app_icon_tile.dart';
import 'project_list_entry.dart';
import 'workbench_project.dart';
import 'workbench_row_backups_column.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_identity.dart';
import 'workbench_row_layout.dart';
import 'workbench_row_source_column.dart';
import 'workbench_verb_columns.dart';

/// Projects that share one git repo: the repo's header row, then each app's
/// row hanging off it on a guide line. The guide runs from under the
/// header's folder down the icon column to the last app's branch.
class const WorkbenchRepoGroup({
  super.key,
  required final RepoGroupEntry repoGroup,

  /// The repo's Commit and Line age; null when the list has no SOURCE.
  required final WorkbenchRowSourceColumn repoSource,

  /// The database the repo's apps share; null when they have none.
  final WorkbenchRowBackupsColumn? repoBackups,

  /// Who is still changing anything in the repo.
  final UnfinishedAgentsNote? unfinishedAgents,

  /// A [ProjectWorkbenchRow] for [project], given its place on the guide.
  required final Widget Function(
    WorkbenchProject project,
    WorkbenchRepoGroupGuide guide,
  )
  appRow,
}) extends StatelessWidget {
  /// How far an app's name line sits in from its group header's.
  static double appIndent(double cellHeight) =>
      cellHeight / 2 + ELayout.typeSize(12);

  @override
  Widget build(BuildContext context) {
    final List<WorkbenchProject> projects = repoGroup.projects;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkbenchRepoGroupHeader(
          repoGroup: repoGroup,
          source: repoSource,
          backups: repoBackups,
          unfinishedAgents: unfinishedAgents,
        ),
        for (final (index, project) in projects.indexed)
          appRow(
            project,
            index == projects.length - 1
                ? WorkbenchRepoGroupGuide.endsAtApp
                : WorkbenchRepoGroupGuide.branchesToApp,
          ),
      ],
    );
  }
}

/// The part of a repo group's guide line a row draws. Rows differ in
/// height, so each draws its own stretch and the stretches meet.
enum WorkbenchRepoGroupGuide() {
  /// The group's header: from under its folder to the row's bottom.
  startsUnderFolder,

  /// An app with more after it: through the whole row, with a branch to
  /// the app's icon.
  branchesToApp,

  /// The group's last app: from the row's top to the branch to its icon.
  endsAtApp,
}

/// Draws [guide]'s stretch of the guide line behind [row], down the middle
/// of the list's leading icons, [iconEdge] square.
class const WorkbenchRepoGroupGuideLine({
  required final WorkbenchRepoGroupGuide guide,
  required final double iconEdge,

  /// Where an app's icon sits when not centered on its row.
  final double? appIconCenterY,
  required final Widget row,
}) extends StatelessWidget {
  static Color get _guideColor => EColors.borderStrong.withValues(alpha: 0.7);

  @override
  Widget build(BuildContext context) {
    final bool startsUnderFolder =
        guide == WorkbenchRepoGroupGuide.startsUnderFolder;
    return CustomPaint(
      painter: _RepoGroupGuidePainter(
        guide: guide,
        guideX: WorkbenchRowLayout.rowPadH + iconEdge / 2,
        folderBottom: WorkbenchRowLayout.rowPadV + iconEdge + 2,
        iconCenterY: startsUnderFolder
            ? WorkbenchRowLayout.rowPadV + iconEdge / 2
            : appIconCenterY,
        branchEndX:
            WorkbenchRowLayout.rowPadH +
            WorkbenchRepoGroup.appIndent(iconEdge) -
            ELayout.typeSize(4),
        color: _guideColor,
      ),
      child: row,
    );
  }
}

class const _RepoGroupGuidePainter({
  required final WorkbenchRepoGroupGuide guide,
  required final double guideX,
  required final double folderBottom,

  /// Where the branch meets the row's icon; null centers it on the row,
  /// where an app's icon sits.
  required final double? iconCenterY,
  required final double branchEndX,
  required final Color color,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint guidePaint = Paint()
      ..color = color
      ..strokeWidth = 1;
    final double branchY = iconCenterY ?? size.height / 2;
    final bool startsUnderFolder =
        guide == WorkbenchRepoGroupGuide.startsUnderFolder;
    canvas.drawLine(
      Offset(guideX, startsUnderFolder ? folderBottom : 0),
      Offset(
        guideX,
        guide == WorkbenchRepoGroupGuide.endsAtApp ? branchY : size.height,
      ),
      guidePaint,
    );
    if (startsUnderFolder) return;
    canvas.drawLine(
      Offset(guideX, branchY),
      Offset(branchEndX, branchY),
      guidePaint,
    );
  }

  @override
  bool shouldRepaint(_RepoGroupGuidePainter oldDelegate) =>
      oldDelegate.guide != guide ||
      oldDelegate.guideX != guideX ||
      oldDelegate.folderBottom != folderBottom ||
      oldDelegate.iconCenterY != iconCenterY ||
      oldDelegate.branchEndX != branchEndX ||
      oldDelegate.color != color;
}

/// A repo group's own row: the repo's folder and name, in SOURCE its Commit
/// and Line age, and in BACKUPS its database. DEPLOY and RUN stay blank: those belong to its
/// apps.
class const WorkbenchRepoGroupHeader({
  required final RepoGroupEntry repoGroup,
  required final WorkbenchRowSourceColumn source,
  final WorkbenchRowBackupsColumn? backups,
  final UnfinishedAgentsNote? unfinishedAgents,
}) extends StatelessWidget {
  static TextStyle get _appCountStyle =>
      EText.label.small.copyWith(color: EColors.textMuted, height: 1.15);

  /// Room the header's name line needs: folder, repo name and app count.
  static double identityWidthNeeded(
    RepoGroupEntry repoGroup, {
    required TextScaler textScaler,
  }) =>
      WorkbenchRowCell.heightFor(textScaler) +
      WorkbenchRowIdentity.iconGap +
      repoGroup.repoName.laidOutWidth(
        WorkbenchRowIdentity.nameStyle,
        textScaler: textScaler,
      ) +
      WorkbenchRowIdentity.leadGap +
      _appCount(repoGroup).laidOutWidth(_appCountStyle, textScaler: textScaler);

  static String _appCount(RepoGroupEntry repoGroup) =>
      repoGroup.projects.length == 1
      ? '1 app'
      : '${repoGroup.projects.length} apps';

  @override
  Widget build(BuildContext context) {
    final WorkbenchVerbColumns? verbColumns = WorkbenchVerbColumns.maybeOf(
      context,
    );
    if (verbColumns != null) {
      return WorkbenchRepoGroupGuideLine(
        guide: WorkbenchRepoGroupGuide.startsUnderFolder,
        iconEdge: verbColumns.iconEdge,
        row: verbColumns.row(
          icon: _folderTile(verbColumns.iconEdge),
          identity: _identity(),
          identityWidth: identityWidthNeeded(
            repoGroup,
            textScaler: MediaQuery.textScalerOf(context),
          ),
          cells: verbColumns.verb == WorkbenchVerb.source
              ? [
                  source.changesCell(showsTitle: false),
                  source.lineAgeCell(showsTitle: false),
                ]
              : const [],
        ),
      );
    }
    final WorkbenchRowLayout layout = WorkbenchRowLayout.of(context);
    return WorkbenchRepoGroupGuideLine(
      guide: WorkbenchRepoGroupGuide.startsUnderFolder,
      iconEdge: layout.cellHeight,
      row: layout.arrange(
        icon: _folderTile(layout.cellHeight),
        iconEdge: layout.cellHeight,
        identity: _identity(),
        cells: {
          WorkbenchColumn.source: source.cells(layout),
          if (backups != null) WorkbenchColumn.backups: backups!.cells(),
        },
      ),
    );
  }

  Widget _identity() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [_repoNameAndAppCount(), ?unfinishedAgents],
  );

  Widget _repoNameAndAppCount() {
    return Row(
      children: [
        Flexible(
          child: Text(
            repoGroup.repoName,
            style: WorkbenchRowIdentity.nameStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        SizedBox(width: WorkbenchRowIdentity.leadGap),
        Text(_appCount(repoGroup), maxLines: 1, style: _appCountStyle),
      ],
    );
  }

  /// The same square as an app icon, so the group's folder and its apps'
  /// icons read as one family.
  Widget _folderTile(double cellHeight) {
    return Container(
      width: cellHeight,
      height: cellHeight,
      decoration: BoxDecoration(
        color: EColors.surfaceInset,
        borderRadius: BorderRadius.circular(
          ProjectAppIconTile.iosCornerRadius(cellHeight),
        ),
        border: Border.all(color: EColors.border),
      ),
      child: Icon(
        Icons.folder_rounded,
        size: cellHeight * 0.55,
        color: EColors.textMuted,
      ),
    );
  }
}
