import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../backups/backup_report.dart';
import '../ui/workbench_action_accents.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_layout.dart';

/// BACKUPS: how long ago a database was last backed up, then how much the
/// backup holds. Either opens its tables. Red while the backup needs a look.
class const WorkbenchRowBackupsColumn({
  /// Null until it is read from the Mac.
  required final BackupReport? report,
  required final String databaseName,
  required final VoidCallback onSelected,
}) {
  static WorkbenchColumnWidths measure({required TextScaler textScaler}) =>
      WorkbenchColumnWidths(
        width: math.max(lastCellWidth(textScaler), sizeCellWidth(textScaler)),
        titleWidth: 0,
      );

  static double lastCellWidth(TextScaler textScaler) =>
      WorkbenchRowCell.widthFor(
        textScaler: textScaler,
        values: const ['just now', '88mo ago', 'none'],
      );

  static double sizeCellWidth(TextScaler textScaler) =>
      WorkbenchRowCell.widthFor(
        textScaler: textScaler,
        values: const ['888.8 MB', '888 bytes'],
      );

  List<Widget?> cells() => [lastCell(), sizeCell()];

  Widget lastCell() {
    final DateTime? lastBackupAt = report
        ?.appFor(databaseName)
        ?.database
        .lastBackupAt;
    return _cell(
      icon: Icons.history_rounded,
      title: 'Last backup',
      value: lastBackupAt?.relativeTimeAgo() ?? 'none',
    );
  }

  Widget sizeCell() {
    final AppBackup? app = report?.appFor(databaseName);
    return _cell(
      icon: Icons.storage_rounded,
      title: 'Backup size',
      value: app != null && app.isReadable ? app.byteCount.asByteSize : '–',
    );
  }

  Widget _cell({
    required IconData icon,
    required String title,
    required String value,
  }) {
    final AppBackup? app = report?.appFor(databaseName);
    final String shownValue = report == null ? '…' : value;
    return WorkbenchRowCell(
      icon: icon,
      accent: WorkbenchActionAccents.backups,
      value: TextSpan(text: shownValue),
      tint: app != null && report!.isAtRisk(app) ? EStatusTone.danger : null,
      tooltip: '$title of $databaseName · $shownValue',
      onActivated: app == null ? null : onSelected,
    );
  }
}
