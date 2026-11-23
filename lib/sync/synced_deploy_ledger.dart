import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:powersync/powersync.dart';

import '../server/deploy_server.dart';
import 'deploy_ledger.dart';
import 'sync_config.dart';

const _logger = ELogger('SyncedDeployLedger');

/// The deploy history ledger and its PowerSync connection.
///
/// Only the process that runs the [DeployServer] (the daemon, or the Mac app
/// when no daemon answers) opens and syncs `workbench_powersync.db`. A second
/// sync client on the same file rewrites the same bucket oplog, so every
/// checkpoint fails its checksum and the bucket re-downloads forever.
class SyncedDeployLedger(final ProviderContainer _syncContainer) {
  static Future<SyncedDeployLedger?> attachTo(
    DeployServer deployServer, {
    PowerSyncOpenFactory Function(String databasePath)? openFactory,
  }) async {
    if (!ethanWorkbenchSyncConfigured()) {
      stdout.writeln(
        'Deploy history ledger skipped (PowerSync not configured in .env)',
      );
      return null;
    }
    final syncContainer = ProviderContainer(
      overrides: [
        syncConfigProvider.overrideWith(
          (ref) => buildEthanWorkbenchSyncConfig(openFactory: openFactory),
        ),
      ],
      // A failed open must reach the catch below; retries never complete.
      retry: (retryCount, error) => null,
    );
    try {
      final manager = await syncContainer.read(
        powerSyncDatabaseManagerProvider.future,
      );
      deployServer.attachLedger(DeployLedger(manager.database));
      stdout.writeln('Deploy history ledger attached');
    } catch (error, stackTrace) {
      _logger.warn('Deploy history ledger not attached', error, stackTrace);
      stdout.writeln('Deploy history ledger not attached: $error');
      syncContainer.dispose();
      return null;
    }
    try {
      await SyncLifecycle.start(syncContainer, followAppForeground: false);
    } catch (error, stackTrace) {
      _logger.warn(
        'PowerSync connect failed; History still reads the local ledger',
        error,
        stackTrace,
      );
    }
    return SyncedDeployLedger(syncContainer);
  }

  void dispose() => _syncContainer.dispose();
}
