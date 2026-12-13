import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../deploy/deploy_trigger.dart';
import '../phone/server_unreachable_notice.dart';
import 'database_restore_check.dart';
import 'project_app_icon_tile.dart';
import 'sync_database_backup.dart';
import 'workbench_project.dart';

/// One row per sync app database: when its newest nightly dump reached this
/// Mac, problems first and then oldest first so a stale backup is at the top.
class const BackupsScreen({super.key, required final DeployTrigger trigger})
    extends StatefulWidget {
  @override
  State<BackupsScreen> createState() => _BackupsScreenState();
}

class _BackupsScreenState() extends State<BackupsScreen> {
  List<WorkbenchProject> _projectPerDatabase = const [];
  bool _loading = true;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadBackups());
  }

  Future<void> _loadBackups() async {
    try {
      final List<WorkbenchProject> projects = await widget.trigger
          .listProjects();
      final Map<String, WorkbenchProject> projectByDatabaseName = {};
      for (final project in projects) {
        final SyncDatabaseBackup? backup = project.syncDatabaseBackup;
        if (backup == null) continue;
        projectByDatabaseName.putIfAbsent(backup.databaseName, () => project);
      }
      if (!mounted) return;
      setState(() {
        _projectPerDatabase = projectByDatabaseName.values.toList()
          ..sort(_oldestBackupFirst);
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  static int _oldestBackupFirst(WorkbenchProject left, WorkbenchProject right) {
    if (left.syncDatabaseBackup!.hasProblem !=
        right.syncDatabaseBackup!.hasProblem) {
      return left.syncDatabaseBackup!.hasProblem ? -1 : 1;
    }
    final DateTime? leftBackupAt = left.syncDatabaseBackup!.lastBackupAt;
    final DateTime? rightBackupAt = right.syncDatabaseBackup!.lastBackupAt;
    if (leftBackupAt == null && rightBackupAt == null) {
      return left.syncDatabaseBackup!.databaseName.compareTo(
        right.syncDatabaseBackup!.databaseName,
      );
    }
    if (leftBackupAt == null) return -1;
    if (rightBackupAt == null) return 1;
    return leftBackupAt.compareTo(rightBackupAt);
  }

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: ELayout.feedContentMaxWidth,
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'Backups',
        actions: [
          TextButton(
            onPressed: () => unawaited(_loadBackups()),
            child: const Text('Refresh'),
          ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return ServerLoadFailureView(
        screenName: 'Backups',
        error: _loadError!,
        onRetry: () => unawaited(_loadBackups()),
      );
    }
    if (_projectPerDatabase.isEmpty) {
      return _message(
        'No sync apps',
        'Apps with a db/powersync.yaml show their database backup here.',
      );
    }
    return EPullToRefresh(
      onRefresh: _loadBackups,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(
          ELayout.spaceXl,
          ELayout.spaceMd,
          ELayout.spaceXl,
          ELayout.spaceXl + 8,
        ),
        itemCount: _projectPerDatabase.length,
        separatorBuilder: (context, index) =>
            const SizedBox(height: ELayout.spaceMd + 2),
        itemBuilder: (context, index) => _backupRow(_projectPerDatabase[index]),
      ),
    );
  }

  Widget _backupRow(WorkbenchProject project) {
    final SyncDatabaseBackup backup = project.syncDatabaseBackup!;
    return ESurface(
      kind: ESurfaceKind.row,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        children: [
          ProjectAppIconTile(iconPngBytes: project.iconPngBytes),
          ELayout.hSpace.lg,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  backup.databaseName,
                  style: EText.projectName,
                  maxLines: 1,
                ),
                const SizedBox(height: 4),
                _newestDumpLine(backup),
                ..._dumpRunProblemLines(backup),
                _restoreCheckLine(backup.restoreCheck),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _newestDumpLine(SyncDatabaseBackup backup) {
    final DateTime? lastBackupAt = backup.lastBackupAt;
    return Text(
      lastBackupAt == null
          ? 'No dump on this Mac'
          : 'Newest dump written ${lastBackupAt.dateAtTime} '
                '(${lastBackupAt.relativeTimeAgo()})',
      style: EText.caption.copyWith(
        color: backup.isStale ? EColors.warning : null,
      ),
    );
  }

  List<Widget> _dumpRunProblemLines(SyncDatabaseBackup backup) {
    return backup.dumpRunProblems.mapL(
      (problem) => Text(
        'Last nightly dump: $problem',
        style: EText.caption.copyWith(color: EColors.warning),
      ),
    );
  }

  Widget _restoreCheckLine(DatabaseRestoreCheck? restoreCheck) {
    if (restoreCheck == null) {
      return Text('Never restore-checked', style: EText.caption);
    }
    final String checkedAgo = restoreCheck.checkedAt.relativeTimeAgo();
    return Text(
      restoreCheck.passed
          ? 'Restore check passed · $checkedAgo'
          : 'Restore check failed (${restoreCheck.outcome}) · $checkedAgo',
      style: EText.caption.copyWith(
        color: restoreCheck.passed ? null : EColors.warning,
      ),
    );
  }

  Widget _message(String title, String detail) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ELayout.spaceXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: EText.projectName),
            const SizedBox(height: 8),
            Text(detail, style: EText.body.medium, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
