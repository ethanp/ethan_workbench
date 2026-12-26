import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import '../ui/dated_fact_row.dart';
import '../ui/failure_card.dart';
import '../ui/verdict_header.dart';
import 'backup_report.dart';

/// Is anything wrong with the backups, and when was the last round?
class const BackupOverview({
  super.key,
  required final BackupReport report,
  required final Map<String, Uint8List?> iconsByDatabaseName,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final List<BackupProblem> problems = report.problems;
    final String appCount =
        '${report.apps.where(report.isInLastRound).length} of '
        '${report.apps.length} apps';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VerdictHeader(
          icon: problems.isEmpty ? Icons.check_rounded : Icons.close_rounded,
          tone: problems.isEmpty ? EStatusTone.success : EStatusTone.danger,
          verdict: switch (problems.length) {
            0 => 'No backup problems',
            1 => '1 backup problem',
            final int count => '$count backup problems',
          },
          caption: '$appCount backed up in the last round',
        ),
        for (final problem in problems) ...[
          ELayout.vSpace.sm,
          _problemCard(problem),
        ],
        ELayout.vSpace.md,
        DatedFactRow(name: 'Last round', moment: report.lastRoundAt),
        DatedFactRow(name: 'Copied to the Mac', moment: report.lastCopiedAt),
        DatedFactRow(
          name: 'Restore check',
          value: _restoreCheckOutcome,
          moment: report.lastRestoreCheckAt,
        ),
      ],
    );
  }

  Widget _problemCard(BackupProblem problem) {
    final double iconSize = ELayout.typeSize(26);
    return FailureCard(
      icon: problem.databaseName == null
          ? Icon(Icons.dns_rounded, size: iconSize, color: EColors.danger)
          : ProjectAppIconTile(
              iconPngBytes: iconsByDatabaseName[problem.databaseName],
              size: iconSize,
            ),
      appName: problem.databaseName,
      whatFailed: problem.label,
      why: problem.detail,
    );
  }

  String get _restoreCheckOutcome {
    if (report.lastRestoreCheckAt == null) return 'Never';
    final int failed = report.apps
        .where((app) => app.database.restoreCheck?.passed == false)
        .length;
    return failed == 0 ? 'All passed' : '$failed failed';
  }
}
