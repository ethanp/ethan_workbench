import 'package:ethan_sync/ethan_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:powersync/sqlite_async.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/mac_status/mac_status_kind.dart';
import 'package:workbench/phone/published_status_tables.dart';
import 'package:workbench/phone/synced_status.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/sync/deploy_history.dart';
import 'package:workbench/sync/powersync_schema.dart';

import '../support/synced_workbench_data_sample.dart';

/// What the Mac really published, read as the phone reads it.
void main() {
  final snapshot = RealDataSnapshot.ofPackageUnderTest();
  final String? skipReason = snapshot.skipReasonUntilTablesExported([
    'mac_status',
    'project_icons',
    'deploy_runs',
  ]);
  late SqliteDatabase realDatabase;

  setUpAll(() async {
    if (skipReason != null) return;
    realDatabase = await snapshot.openWith(workbenchSchema);
  });

  tearDownAll(() async {
    if (skipReason == null) await realDatabase.close();
  });

  test('every published kind reads, and projects have icons', () async {
    final tables = PublishedStatusTables(realDatabase);
    final status = SyncedStatus(SampleSyncedTables(tables));
    // Only the kinds in the snapshot: one added since has no row in it.
    for (final kind in await tables.kindsWrittenSinceLastAsked()) {
      await switch (kind) {
        MacStatusKind.projects => status.projects(),
        MacStatusKind.deployQueue => status.deployQueue(),
        MacStatusKind.localRuns => status.localRuns(),
        MacStatusKind.agents => status.openAgents(),
        MacStatusKind.plans => status.plans(),
        MacStatusKind.backups => status.backupReport(),
        MacStatusKind.slowChecks => status.slowChecks(),
        MacStatusKind.repos => status.repos(),
        MacStatusKind.releaseTrain => status.releaseTrain(),
        MacStatusKind.heldCheckouts => status.heldCheckouts(),
        MacStatusKind.factory => status.factory(),
      };
    }

    final List<WorkbenchProject> projects = await status.projects();
    expect(projects, isNotEmpty);
    expect(projects.any((project) => project.iconPngBytes != null), isTrue);
    expect((await status.backupReport()).apps, isNotEmpty);
    expect((await status.repos()).repos, isNotEmpty);
  }, skip: skipReason);

  test('deploy history pages back to its start, and a finished deploy has its '
      'log', () async {
    final history = DeployHistory(realDatabase);
    final List<DeployRunRecord> newest = await history.listHistoryPage();
    expect(newest, isNotEmpty);
    final List<DeployRunRecord> before = await history.listHistoryPage(
      startedBefore: newest.last.startedAt,
    );
    expect(
      before.every((run) => run.startedAt.isBefore(newest.last.startedAt)),
      isTrue,
    );
    final DeployRunRecord succeeded = newest.firstWhere(
      (run) => run.status == DeployJobStatus.succeeded,
    );
    expect((await history.fetchJob(succeeded.runId))!.log, isNotEmpty);
  }, skip: skipReason);
}
