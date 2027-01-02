import 'package:ethan_sync/headless.dart';
import 'package:ethan_utils/headless.dart';
import 'package:powersync_core/powersync_core.dart';

import '../app_identity.dart';
import 'powersync_schema.dart';

const _log = ELogger('WorkbenchSync');

/// How the Mac's daemon and the phone each sync a copy of the same tables with
/// the home server.
abstract final class WorkbenchSyncConfig() {
  /// [openFactory] is for a process that does not link SQLite.
  static SyncConfig fromEnv({
    PowerSyncOpenFactory Function(String databasePath)? openFactory,
  }) => HomeServerEnv.syncConfig(
    databasePath: AppIdentity.resolveLocalDatabasePath,
    appName: AppIdentity.syncAppName,
    powersyncPort: 8084,
    postgrestPort: 3007,
    schema: workbenchSchema,
    // Only the daemon writes, so only it uploads.
    upload: UploadSettings(
      strategy: CoalescingBatchUploadStrategy(),
      conflictColumns: const {'deploy_state': 'project_id,platform'},
    ),
    onSyncError: _log.warn,
    openFactory: openFactory,
  );
}
