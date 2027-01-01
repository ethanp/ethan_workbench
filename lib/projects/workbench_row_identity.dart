import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../agents/unfinished_agents_note.dart';
import 'project_app_icon_tile.dart';
import '../backups/sync_database_backup.dart';
import 'workbench_project.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_layout.dart';

/// A project's name, at the column's trailing edge its database backup when
/// that is overdue, and under them who is still changing it. The app icon beside it belongs to the row's layout.
class const WorkbenchRowIdentity({
  required final WorkbenchProject project,

  /// For a name column too narrow to hold both on one line.
  final bool backupUnderName = false,
  final UnfinishedAgentsNote? unfinishedAgents,

  /// Pressing the name. Null where the name leads nowhere.
  final VoidCallback? onSelected,
}) extends StatelessWidget {
  /// Between the leading icon and the name, here and on a repo group's
  /// header.
  static double get leadGap => ELayout.typeSize(8);

  /// Between a row's leading icon and the content beside it.
  static double get iconGap => ELayout.typeSize(13);

  static TextStyle get nameStyle => EText.label.medium.copyWith(
    color: EColors.textPrimary,
    fontWeight: FontWeight.w700,
    height: 1.2,
  );

  /// Room [project] needs: its app icon, the whole name, and its
  /// overdue backup.
  static double widthNeeded(
    WorkbenchProject project, {
    required TextScaler textScaler,
  }) =>
      WorkbenchRowCell.heightFor(textScaler) * WorkbenchRowLayout.appIconCells +
      iconGap +
      project.name.laidOutWidth(nameStyle, textScaler: textScaler) +
      (project.isBackupOverdue
          ? leadGap +
                WorkbenchBackupWarning.overdue(project.syncDatabaseBackup!)
                    .widthNeeded(textScaler)
          : 0);

  /// [widthNeeded] with [backupUnderName], beside an icon [iconEdge] square.
  static double widthNeededStacked(
    WorkbenchProject project, {
    required UnfinishedAgentsNote? unfinishedAgents,
    required double iconEdge,
    required TextScaler textScaler,
  }) =>
      iconEdge +
      iconGap +
      [
        project.name.laidOutWidth(nameStyle, textScaler: textScaler),
        if (project.isBackupOverdue)
          WorkbenchBackupWarning.overdue(project.syncDatabaseBackup!)
              .widthNeeded(textScaler),
        ?unfinishedAgents?.widthNeeded(textScaler),
      ].reduce(math.max);

  @override
  Widget build(BuildContext context) {
    final Widget name = _nameAndNotes();
    if (onSelected == null) return name;
    return Tooltip(
      message: 'Deploys of ${project.name}',
      child: InkWell(onTap: onSelected, child: name),
    );
  }

  Widget _nameAndNotes() {
    final bool backupTakesOwnLine = project.isBackupOverdue && backupUnderName;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (backupTakesOwnLine) ...[
          _appName(),
          WorkbenchBackupWarning.overdue(project.syncDatabaseBackup!),
        ] else
          _nameBesideBackup(),
        ?unfinishedAgents,
      ],
    );
  }

  Widget _nameBesideBackup() {
    return Row(
      children: [
        Expanded(child: _appName()),
        if (project.isBackupOverdue) ...[
          SizedBox(width: leadGap),
          WorkbenchBackupWarning.overdue(project.syncDatabaseBackup!),
        ],
      ],
    );
  }

  Widget _appName() => WorkbenchProjectName(
    name: project.name,
    iconPngBytes: project.iconPngBytes,
  );
}

/// A list row's name, tinted from its launcher icon.
class const WorkbenchProjectName({
  required final String name,
  required final Uint8List? iconPngBytes,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = iconPngBytes;
    Widget label(Color? color) => Text(
      name,
      style: WorkbenchRowIdentity.nameStyle.copyWith(color: color),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (bytes == null) return label(null);
    return FutureBuilder<Color>(
      future: ProjectAppIconTile.titleColor(bytes),
      builder: (context, snapshot) => label(snapshot.data),
    );
  }
}

/// Why a row is red, under or beside its name.
class const WorkbenchBackupWarning({
  required final String caption,
  required final String tooltip,
}) extends StatelessWidget {
  /// `No backup in 2d`, or `No backup` when this Mac has none.
  factory overdue(SyncDatabaseBackup syncDatabaseBackup) {
    final DateTime? lastBackupAt = syncDatabaseBackup.lastBackupAt;
    final String databaseName = syncDatabaseBackup.databaseName;
    if (lastBackupAt == null) {
      return WorkbenchBackupWarning(
        caption: 'No backup',
        tooltip: 'No backup of $databaseName on this Mac',
      );
    }
    return WorkbenchBackupWarning(
      caption: 'No backup in ${lastBackupAt.relativeTimeShort()}',
      tooltip:
          'Last backup of $databaseName on this Mac · '
          '${lastBackupAt.dateAtTime} (${lastBackupAt.relativeTimeAgo()})',
    );
  }

  static double get _iconSize => ELayout.typeSize(12);
  static double get _iconGap => ELayout.typeSize(3);

  static TextStyle get _captionStyle =>
      EText.label.small.copyWith(color: EColors.danger, height: 1.15);

  double widthNeeded(TextScaler textScaler) =>
      (_iconSize +
              _iconGap +
              caption.laidOutWidth(_captionStyle, textScaler: textScaler))
          .ceilToDouble();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_rounded, size: _iconSize, color: EColors.danger),
          SizedBox(width: _iconGap),
          Flexible(
            child: Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _captionStyle,
            ),
          ),
        ],
      ),
    );
  }
}

/// The red behind a row whose backup needs a look. Rounded like the inside of
/// the list's panel, so the last row's red stays within the panel's corners.
class const WorkbenchRedRow({required final Widget row})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: EColors.dangerSoft,
      borderRadius: BorderRadius.circular(
        WorkbenchRowLayout.panelRadius - WorkbenchRowLayout.panelBorderWidth,
      ),
    ),
    child: row,
  );
}
