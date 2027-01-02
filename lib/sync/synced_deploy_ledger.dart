import 'dart:io';

import 'package:ethan_sync/headless.dart';
import 'package:ethan_utils/headless.dart';
import 'package:riverpod/riverpod.dart';
import 'package:powersync_core/powersync_core.dart';

import '../app_identity.dart';
import '../server/deploy_server.dart';
import 'deploy_ledger.dart';
import 'ledger_ownership.dart';
import 'powersync_schema.dart';

const _logger = ELogger('SyncedDeployLedger');
const _syncLog = ELogger('WorkbenchSync');

/// The deploy history ledger and its PowerSync connection.
///
/// Only the process that runs the [DeployServer] (the daemon, or the Mac app
/// when no daemon answers) opens and syncs `workbench_powersync.db`. A second
/// sync client on the same file rewrites the same bucket oplog, so every
/// checkpoint fails its checksum and the bucket re-downloads forever, and it
/// corrupts the file's indexes. [LedgerOwnership] enforces that.
class SyncedDeployLedger(
  final ProviderContainer _syncContainer,
  final PowerSyncDatabase _database,
  final LedgerOwnership _ledgerOwnership,
) {
  static Future<SyncedDeployLedger?> attachTo(
    DeployServer deployServer, {
    PowerSyncOpenFactory Function(String databasePath)? openFactory,
  }) async {
    if (!HomeServerEnv.isConfigured()) {
      stdout.writeln(
        'Deploy history ledger skipped (PowerSync not configured in .env)',
      );
      return null;
    }
    final String databasePath = await AppIdentity.resolveLocalDatabasePath();
    final LedgerOwnership? ledgerOwnership = await LedgerOwnership.claim(
      databasePath,
    );
    if (ledgerOwnership == null) {
      stdout.writeln(
        'Deploy history ledger skipped (another workbench process has it open)',
      );
      return null;
    }
    final syncContainer = ProviderContainer(
      overrides: [
        syncConfigProvider.overrideWith(
          (ref) => HomeServerEnv.syncConfig(
            // The daemon and companion must open the same ledger file.
            databasePath: AppIdentity.resolveLocalDatabasePath,
            appName: AppIdentity.syncAppName,
            powersyncPort: 8084,
            postgrestPort: 3007,
            schema: workbenchSchema,
            upload: UploadSettings(
              strategy: CoalescingBatchUploadStrategy(),
              conflictColumns: const {'deploy_state': 'project_id,platform'},
            ),
            onSyncError: _syncLog.warn,
            openFactory: openFactory,
          ),
        ),
      ],
      // A failed open must reach the catch below; retries never complete.
      retry: (retryCount, error) => null,
    );
    final PowerSyncDatabase database;
    try {
      final manager = await syncContainer.read(
        powerSyncDatabaseManagerProvider.future,
      );
      database = manager.database;
      deployServer
        ..attachLedger(DeployLedger(database))
        ..publishStatusThrough(database);
      stdout.writeln('Deploy history ledger attached');
    } catch (error, stackTrace) {
      _logger.warn('Deploy history ledger not attached', error, stackTrace);
      stdout.writeln('Deploy history ledger not attached: $error');
      syncContainer.dispose();
      await ledgerOwnership.release();
      return null;
    }
    try {
      // Its initial connect is the launch connect.
      await syncContainer.read(syncConnectionProvider.future);
    } catch (error, stackTrace) {
      _logger.warn(
        'PowerSync connect failed; the Deploys screen still reads the local ledger',
        error,
        stackTrace,
      );
    }
    return SyncedDeployLedger(syncContainer, database, ledgerOwnership);
  }

  /// Stops syncing, closes the ledger file, then lets another process own it.
  Future<void> dispose() async {
    _syncContainer.dispose();
    await _database.close();
    await _ledgerOwnership.release();
  }
}
