import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'backed_up_data.dart';
import '../mac_status/mac_status_kind.dart';
import '../phone/mac_presence.dart';
import 'backup_problem_card.dart';
import 'backup_report.dart';
import 'backup_watch.dart';

/// One app's newest backup: what is wrong with it and what each table holds.
class const DatabaseBackupScreen({
  super.key,
  required final BackupWatch watch,
  required final String databaseName,
  final Uint8List? iconPngBytes,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ShowsMacStatus(
    statusUpdates: watch.trigger.statusUpdates,
    kinds: const {MacStatusKind.backups},
    child: _screen(),
  );

  Widget _screen() {
    return EScaffoldShell(
      appBar: EAppHeader(eyebrow: 'Backups', title: databaseName),
      body: ListenableBuilder(listenable: watch, builder: (_, _) => _body()),
    );
  }

  Widget _body() {
    final BackupReport? report = watch.report;
    final AppBackup? app = report?.appFor(databaseName);
    if (report == null || app == null) {
      return Center(
        child: Text('No backup of $databaseName.', style: EText.body.medium),
      );
    }
    final DateTime? backupAt = app.database.lastBackupAt;
    return EPageScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (backupAt != null)
            Text(
              [
                'Backed up ${backupAt.relativeTimeAgo()}',
                if (app.isReadable) ...[
                  '${app.rowCount.withThousandsSeparators} rows',
                  app.byteCount.asByteSize,
                ],
              ].join(' · '),
              style: EText.caption,
            ),
          for (final problem in report.problemsOf(app)) ...[
            ELayout.vSpace.sm,
            BackupProblemCard(problem: problem, iconPngBytes: iconPngBytes),
          ],
          ELayout.vSpace.md,
          BackedUpTableList(app: app),
        ],
      ),
    );
  }
}
