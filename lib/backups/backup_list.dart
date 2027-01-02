import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../phone/server_unreachable_notice.dart';
import '../projects/project_app_icon_tile.dart';
import '../projects/workbench_list_status_line.dart';
import '../projects/workbench_project_list.dart';
import '../projects/workbench_row_backups_column.dart';
import '../projects/workbench_row_identity.dart';
import '../projects/workbench_verb_columns.dart';
import 'backup_report.dart';
import 'backup_watch.dart';

/// The compact list's Backups: a row per app database, under the same column
/// headers and in the same panel as the other verbs.
class const BackupList({
  required final BackupWatch watch,
  required final WorkbenchVerbColumns columns,
  required final Map<String, Uint8List?> iconsByDatabaseName,
  required final ValueChanged<String> onDatabaseSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final BackupReport? report = watch.report;
    if (report == null) {
      final Object? loadError = watch.loadError;
      if (loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return ServerLoadFailureView(
        screenName: 'Backups',
        error: loadError,
        onRetry: () => unawaited(watch.load()),
      );
    }
    if (report.apps.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(ELayout.spaceXl),
          child: Text(
            'Apps with a db/powersync.yaml show their backups here.',
            style: EText.body.medium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return WorkbenchProjectList(
      columnHeaders: columns.headers(),
      statusLine: _lastRoundStatus(report),
      entryCount: report.apps.length,
      entryBuilder: (index) =>
          _databaseRow(context, report, report.apps[index]),
      onRefresh: watch.refresh,
    );
  }

  Widget _lastRoundStatus(BackupReport report) {
    final String lastRound = report.lastRoundAt == null
        ? 'No round yet'
        : 'Last round ${report.lastRoundAt!.relativeTimeAgo()}';
    final String? copied = report.lastCopiedAt == null
        ? null
        : 'copied ${report.lastCopiedAt!.relativeTimeAgo()}';
    return WorkbenchListStatusLine(
      tooltip: [lastRound, ?copied, 'click to read again'].join(' · '),
      captionsLongestFirst: [
        if (copied != null) '$lastRound · $copied',
        lastRound,
      ],
      onActivated: () => unawaited(watch.refresh()),
    );
  }

  Widget _databaseRow(
    BuildContext context,
    BackupReport report,
    AppBackup app,
  ) {
    final String databaseName = app.database.databaseName;
    final Uint8List? iconPngBytes = iconsByDatabaseName[databaseName];
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final WorkbenchRowBackupsColumn backups = WorkbenchRowBackupsColumn(
      report: report,
      databaseName: databaseName,
      onSelected: () => onDatabaseSelected(databaseName),
    );
    final WorkbenchBackupWarning? warning = _warningFor(report, app);
    final Widget row = columns.row(
      icon: ProjectAppIconTile(
        iconPngBytes: iconPngBytes,
        size: columns.iconEdge,
      ),
      identity: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WorkbenchProjectName(name: databaseName, iconPngBytes: iconPngBytes),
          ?warning,
        ],
      ),
      identityWidth:
          columns.iconEdge +
          WorkbenchRowIdentity.iconGap +
          math.max(
            databaseName.laidOutWidth(
              WorkbenchRowIdentity.nameStyle,
              textScaler: textScaler,
            ),
            warning?.widthNeeded(textScaler) ?? 0,
          ),
      cells: backups.cells(),
    );
    if (warning == null) return row;
    return WorkbenchRedRow(row: row);
  }

  /// Null when the row is not red.
  WorkbenchBackupWarning? _warningFor(BackupReport report, AppBackup app) {
    final BackupProblem? problem = report.problemsOf(app).firstOrNull;
    if (problem != null) {
      return WorkbenchBackupWarning(
        caption: problem.label,
        tooltip: problem.detail,
      );
    }
    if (!app.database.isOverdue) return null;
    return WorkbenchBackupWarning.overdue(app.database);
  }
}
