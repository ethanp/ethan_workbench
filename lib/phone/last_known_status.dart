import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'server_request_exception.dart';
import 'synced_workbench_data.dart';

const _log = ELogger('LastKnownStatus');

/// That the status on screen is not current: how old it is, and why.
class const LastKnownStatus({
  /// Null on a phone that has never heard from the Mac.
  required final DateTime? asOf,

  /// Null while the Mac can be reached, but not what it reports: commands then
  /// still work.
  required final ServerUnreachableCause? whyMacIsUnreachable,
}) {
  static const _syncIsDown = 'The home server is not sending updates.';

  bool get isMacAway => whyMacIsUnreachable != null;

  /// What is missing, and what to do about it.
  String get reason => switch (whyMacIsUnreachable) {
    null => _syncIsDown,
    final cause => [cause.headline, ?cause.nextStep].join(' '),
  };

  /// For the strip under every title.
  String get line => [
    if (asOf case final DateTime time) 'As of ${_caption(time)}.',
    reason,
  ].join(' ');

  static String _caption(DateTime time) {
    final DateTime local = time.toLocal();
    final String clockTime = DateFormat('h:mm a').format(local);
    final DateTime now = clock.now();
    return local.year == now.year &&
            local.month == now.month &&
            local.day == now.day
        ? clockTime
        : '${DateFormat('EEE, MMM d').format(local)}, $clockTime';
  }

  @override
  bool operator ==(Object other) =>
      other is LastKnownStatus &&
      other.asOf == asOf &&
      other.whyMacIsUnreachable == whyMacIsUnreachable;

  @override
  int get hashCode => Object.hash(asOf, whyMacIsUnreachable);
}

/// When this phone last heard from the Mac, kept for when the app next opens
/// without a network.
class const LastHeardFile({
  final Future<Directory> Function() _directory =
      getApplicationSupportDirectory,
}) {
  Future<File> _file() async =>
      File(path.join((await _directory()).path, 'mac_last_heard'));

  /// Null before the first [remember], and when what was kept cannot be read.
  Future<DateTime?> recall() async {
    try {
      final File file = await _file();
      if (!await file.exists()) return null;
      return DateTime.tryParse(await file.readAsString());
    } catch (error, stackTrace) {
      _log.warn('Could not read when the Mac was heard', error, stackTrace);
      return null;
    }
  }

  /// Best effort.
  Future<void> remember(DateTime heardAt) async {
    try {
      final File file = await _file();
      await file.parent.create(recursive: true);
      await file.writeAsString(heardAt.toUtc().toIso8601String(), flush: true);
    } catch (error, stackTrace) {
      _log.warn('Could not keep when the Mac was heard', error, stackTrace);
    }
  }
}

/// Null while what is on screen is current. The one place that decides how old
/// the phone's status is, for the strip and for whatever looks different while
/// the Mac is away.
class LastKnownStatusWatch({
  required final ValueListenable<ServerUnreachableException?>
  _whyMacIsUnreachable,

  /// When the daemon last answered anything.
  required final ValueListenable<DateTime?> _lastAnsweredAt,
  required final SyncedWorkbenchData _syncedData,
  required final LastHeardFile _lastHeardFile,
}) extends ChangeNotifier implements ValueListenable<LastKnownStatus?> {
  this {
    _inputs.addListener(_decide);
    _startSyncGrace();
    unawaited(_recall());
  }

  /// Sync takes a moment to connect, and drops and comes back by itself.
  static const _syncMayBeDownFor = Duration(seconds: 10);
  static const _timeBetweenWrites = Duration(seconds: 30);

  late final Listenable _inputs = Listenable.merge([
    _whyMacIsUnreachable,
    _lastAnsweredAt,
    _syncedData.isConnected,
    _syncedData.isCaughtUp,
  ]);

  /// The latest moment that what this phone holds is known to describe.
  DateTime? _lastHeardAt;
  DateTime? _writtenHeardAt;
  Timer? _syncGrace;
  bool _isSyncOverdue = false;
  bool _isPaused = false;
  bool _isDisposed = false;
  LastKnownStatus? _lastKnownStatus;

  @override
  LastKnownStatus? get value => _lastKnownStatus;

  Future<void> _recall() async {
    final DateTime? recalled = await _lastHeardFile.recall();
    if (_isDisposed || recalled == null) return;
    _heardAt(recalled);
    _decide();
  }

  void _startSyncGrace() {
    _syncGrace?.cancel();
    _isSyncOverdue = false;
    if (_isPaused || _syncedData.isConnected.value) {
      _syncGrace = null;
      return;
    }
    _syncGrace = Timer(_syncMayBeDownFor, () {
      _isSyncOverdue = true;
      _decide();
    });
  }

  /// The app left the screen, where sync is closed on purpose.
  void pause() {
    _isPaused = true;
    _startSyncGrace();
    if (_lastHeardAt case final DateTime heardAt) _write(heardAt);
  }

  void resume() {
    _isPaused = false;
    _startSyncGrace();
    _decide();
  }

  void _heardAt(DateTime moment) {
    if (_lastHeardAt?.isBefore(moment) ?? true) _lastHeardAt = moment;
  }

  void _write(DateTime heardAt) {
    if (_writtenHeardAt == heardAt) return;
    _writtenHeardAt = heardAt;
    unawaited(_lastHeardFile.remember(heardAt));
  }

  void _decide() {
    final bool isConnected = _syncedData.isConnected.value;
    if (isConnected) {
      _syncGrace?.cancel();
      _syncGrace = null;
      _isSyncOverdue = false;
    } else if (_syncGrace == null && !_isPaused) {
      _startSyncGrace();
    }

    final ServerUnreachableException? unreachable = _whyMacIsUnreachable.value;
    // What the Mac said up to then is here only if sync has brought it.
    if (_syncedData.isCaughtUp.value) {
      final DateTime? macLastSeenAt = unreachable == null
          ? _lastAnsweredAt.value
          : unreachable.lastSeenAt;
      if (macLastSeenAt != null) _heardAt(macLastSeenAt);
    }
    if (_lastHeardAt case final DateTime heardAt
        when unreachable != null ||
            _writtenHeardAt == null ||
            heardAt.difference(_writtenHeardAt!) >= _timeBetweenWrites) {
      _write(heardAt);
    }

    final LastKnownStatus? decided = unreachable != null || _isSyncOverdue
        ? LastKnownStatus(
            asOf: _lastHeardAt,
            whyMacIsUnreachable: unreachable?.cause,
          )
        : null;
    if (decided == _lastKnownStatus) return;
    _lastKnownStatus = decided;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _syncGrace?.cancel();
    _inputs.removeListener(_decide);
    super.dispose();
  }
}
