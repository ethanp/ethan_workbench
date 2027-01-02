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
  final bool isNotExported = snapshot.skipReasonUntilExported != null;
  late SqliteDatabase realDatabase;

  setUpAll(() async {
    if (isNotExported) return;
    realDatabase = await snapshot.openWith(workbenchSchema);
  });

  tearDownAll(() async {
    if (!isNotExported) await realDatabase.close();
  });

  test('every kind reads, and every project has its icon', () async {
    final tables = PublishedStatusTables(realDatabase);
    final status = SyncedStatus(SampleSyncedTables(tables));
    expect(
      await tables.kindsWrittenSinceLastAsked(),
      MacStatusKind.values.toSet(),
    );

    final List<WorkbenchProject> projects = await status.projects();
    expect(projects, isNotEmpty);
    expect(projects.any((project) => project.iconPngBytes != null), isTrue);
    await status.deployQueue();
    await status.localRuns();
    await status.openAgents();
    await status.plans();
    await status.slowChecks();
    await status.releaseTrain();
    await status.heldCheckouts();
    await status.factory();
    expect((await status.backupReport()).apps, isNotEmpty);
    expect((await status.repos()).repos, isNotEmpty);
  }, skip: isNotExported);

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
  }, skip: isNotExported);
}
