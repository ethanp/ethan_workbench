import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/dated_fact_row.dart';
import '../ui/verdict_header.dart';
import 'backup_problem_card.dart';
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
          verdict: report.verdict,
          caption: '$appCount backed up in the last round',
        ),
        for (final problem in problems) ...[
          ELayout.vSpace.sm,
          BackupProblemCard(
            problem: problem,
            iconPngBytes: iconsByDatabaseName[problem.databaseName],
          ),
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

  String get _restoreCheckOutcome {
    if (report.lastRestoreCheckAt == null) return 'Never';
    final int failed = report.apps
        .where((app) => app.database.restoreCheck?.passed == false)
        .length;
    return failed == 0 ? 'All passed' : '$failed failed';
  }
}
