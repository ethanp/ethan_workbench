import 'dart:async';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:powersync/powersync.dart';
import 'package:riverpod/riverpod.dart';

import '../mac_status/mac_status_kind.dart';
import '../sync/deploy_history.dart';
import '../sync/workbench_sync_config.dart';
import 'published_status_tables.dart';
import 'synced_workbench_data.dart';

const _log = ELogger('PhoneDatabase');

/// The phone's PowerSync database. Opens at once, with the home server out of
/// reach too, and syncs while the app is on screen.
class PhoneDatabase._(
  final ProviderContainer _syncContainer,
  final PowerSyncDatabase _database,
) implements SyncedWorkbenchData {
  this {
    _statusSubscription = _database.statusStream.listen(_followSyncStatus);
    _tableSubscription = _database
        .onChange(
          const ['mac_status', 'project_icons', 'deploy_runs'],
          throttle: const Duration(milliseconds: 50),
          triggerImmediately: false,
        )
        .asyncMap((change) => _changeIn(change.tables))
        .listen(
          _changes.add,
          onError: (Object error, StackTrace stackTrace) =>
              _log.warn('Could not read what changed', error, stackTrace),
        );
  }

  /// Does not wait for the home server.
  static Future<PhoneDatabase> open() async {
    final syncContainer = ProviderContainer(
      overrides: [
        syncConfigProvider.overrideWith((ref) => WorkbenchSyncConfig.fromEnv()),
      ],
      // A failed open must reach whoever waits for it.
      retry: (retryCount, error) => null,
    );
    final PowerSyncDatabaseManager manager = await syncContainer.read(
      powerSyncDatabaseManagerProvider.future,
    );
    unawaited(_connect(syncContainer));
    return PhoneDatabase._(syncContainer, manager.database);
  }

  static Future<void> _connect(ProviderContainer syncContainer) async {
    try {
      await SyncLifecycle.start(syncContainer);
    } catch (error, stackTrace) {
      _log.warn('Sync did not start', error, stackTrace);
    }
  }

  late final StreamSubscription<SyncStatus> _statusSubscription;
  late final StreamSubscription<SyncedChange> _tableSubscription;
  final _changes = StreamController<SyncedChange>.broadcast();
  final _isConnected = ValueNotifier(false);
  final _isCaughtUp = ValueNotifier(false);

  /// [_isCaughtUp] only once a sync has completed after this: right after
  /// connecting, nothing is downloading yet either.
  DateTime? _connectedAt;

  late bool _hadSynced = hasSynced;
  late final _publishedTables = PublishedStatusTables(_database);

  @override
  bool get hasSynced => _database.currentStatus.hasSynced ?? false;

  @override
  ValueListenable<bool> get isConnected => _isConnected;

  @override
  ValueListenable<bool> get isCaughtUp => _isCaughtUp;

  @override
  Stream<SyncedChange> get changes => _changes.stream;

  @override
  late final DeployHistory deployHistory = DeployHistory(_database);

  void _followSyncStatus(SyncStatus status) {
    if (!status.connected) {
      _connectedAt = null;
    } else {
      // To the second, as the time of a sync is kept.
      _connectedAt ??= clock.now().subtract(const Duration(seconds: 1));
    }
    _isConnected.value = status.connected;
    _isCaughtUp.value =
        status.connected &&
        !status.downloading &&
        (status.lastSyncedAt?.isAfter(_connectedAt!) ?? false);
    if (!_hadSynced && hasSynced) {
      _hadSynced = true;
      // Whoever found nothing looks again, for what is really not there.
      _changes.add(
        SyncedChange(
          kinds: MacStatusKind.values.toSet(),
          inDeployHistory: true,
        ),
      );
    }
  }

  Future<SyncedChange> _changeIn(Set<String> tables) async {
    final bool didIconsChange = tables.contains('project_icons');
    if (didIconsChange) _publishedTables.forgetIcons();
    return SyncedChange(
      kinds: {
        if (didIconsChange) MacStatusKind.projects,
        if (tables.contains('mac_status'))
          ...await _publishedTables.kindsWrittenSinceLastAsked(),
      },
      inDeployHistory: tables.contains('deploy_runs'),
    );
  }

  @override
  Future<PublishedStatus?> published(MacStatusKind kind) =>
      _publishedTables.published(kind);

  @override
  Future<Map<String, Uint8List>> projectIcons() => _publishedTables.icons();

  @override
  Future<void> close() async {
    await _statusSubscription.cancel();
    await _tableSubscription.cancel();
    await _changes.close();
    _syncContainer.dispose();
    await _database.close();
  }
}
