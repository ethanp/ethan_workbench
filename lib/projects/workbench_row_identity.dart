import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'project_app_icon_tile.dart';
import 'sync_database_backup.dart';
import 'workbench_project.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_layout.dart';

/// A project's app icon, as tall as the row's cells, then its name. The
/// age of its database backup, when it has one, sits at the column's
/// trailing edge so backup ages line up down the list.
class const WorkbenchRowIdentity({required final WorkbenchProject project})
    extends StatelessWidget {
  /// Between the leading icon and the name, here and on a repo group's
  /// header.
  static double get leadGap => ELayout.typeSize(8);

  static TextStyle get nameStyle => EText.label.medium.copyWith(
    color: EColors.textPrimary,
    fontWeight: FontWeight.w700,
    height: 1.2,
  );

  /// Room [project] needs: icon, the whole name, and its backup age.
  static double widthNeeded(
    WorkbenchProject project, {
    required TextScaler textScaler,
  }) =>
      WorkbenchRowCell.heightFor(textScaler) +
      leadGap +
      project.name.laidOutWidth(nameStyle, textScaler: textScaler) +
      (project.syncDatabaseBackup == null
          ? 0
          : leadGap + WorkbenchBackupAge.widthFor(textScaler));

  @override
  Widget build(BuildContext context) {
    final SyncDatabaseBackup? syncDatabaseBackup = project.syncDatabaseBackup;
    return Row(
      children: [
        ProjectAppIconTile(
          iconPngBytes: project.iconPngBytes,
          size: WorkbenchRowLayout.of(context).cellHeight,
        ),
        SizedBox(width: leadGap),
        Expanded(child: _appName()),
        if (syncDatabaseBackup != null) ...[
          SizedBox(width: leadGap),
          WorkbenchBackupAge(syncDatabaseBackup: syncDatabaseBackup),
        ],
      ],
    );
  }

  Widget _appName() {
    final bytes = project.iconPngBytes;
    Widget label(Color? color) => Text(
      project.name,
      style: nameStyle.copyWith(color: color),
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

/// Database glyph, then how long ago the newest backup on this Mac was
/// made (`9h`): muted while recent, warning-toned when old or missing.
class const WorkbenchBackupAge({
  required final SyncDatabaseBackup syncDatabaseBackup,
}) extends StatelessWidget {
  static double get _iconSize => ELayout.typeSize(11);
  static double get _iconGap => ELayout.typeSize(3);

  static TextStyle get _ageStyle =>
      EText.label.small.copyWith(color: EColors.textMuted, height: 1.15);

  /// Every age takes this width, right-aligned, so ages line up down the
  /// list whatever their unit.
  static double widthFor(TextScaler textScaler) {
    final DateTime now = DateTime.now();
    final double widestAge = [
      _noBackupCaption,
      for (final Duration age in const [
        Duration.zero,
        Duration(minutes: 59),
        Duration(hours: 23),
        Duration(days: 6),
        Duration(days: 29),
        Duration(days: 364),
        Duration(days: 3650),
      ])
        now.subtract(age).relativeTimeShort(),
    ].widestLaidOutWidth(_ageStyle, textScaler: textScaler);
    return (_iconSize + _iconGap + widestAge).ceilToDouble();
  }

  static const _noBackupCaption = 'none';

  @override
  Widget build(BuildContext context) {
    final Color ageColor = syncDatabaseBackup.needsAttention
        ? EColors.warning
        : EColors.textMuted;
    return Tooltip(
      message: _backupTooltip(),
      child: SizedBox(
        width: widthFor(MediaQuery.textScalerOf(context)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Icon(
              Icons.storage_rounded,
              size: _iconSize,
              color: ageColor.withValues(alpha: 0.8),
            ),
            SizedBox(width: _iconGap),
            Text(
              syncDatabaseBackup.lastBackupAt?.relativeTimeShort() ??
                  _noBackupCaption,
              maxLines: 1,
              style: _ageStyle.copyWith(color: ageColor),
            ),
          ],
        ),
      ),
    );
  }

  String _backupTooltip() {
    final DateTime? lastBackupAt = syncDatabaseBackup.lastBackupAt;
    if (lastBackupAt == null) {
      return 'No backup of ${syncDatabaseBackup.databaseName} on this Mac';
    }
    return 'Last backup of ${syncDatabaseBackup.databaseName} on this Mac · '
        '${lastBackupAt.dateAtTime} (${lastBackupAt.relativeTimeAgo()})';
  }
}
