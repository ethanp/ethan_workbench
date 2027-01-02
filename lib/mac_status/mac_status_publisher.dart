import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:ethan_sync/powersync_upsert.dart';
import 'package:ethan_utils/headless.dart';
import 'package:powersync_core/sqlite_async.dart';

import '../version_skew/workbench_version.dart';
import 'mac_status_kind.dart';

const _log = ELogger('MacStatusPublisher');

/// Keeps the synced `mac_status` and `project_icons` rows saying what the Mac's
/// daemon knows, so that the phone can read it with the Mac asleep.
///
/// The only writer of both tables. PowerSync keeps every version of a row until
/// it is compacted, so a row is written only when what it says has changed, and
/// never to say that the Mac is still there.
class MacStatusPublisher({
  /// The ledger's, which one process at a time has open.
  required final SqliteConnection _database,

  /// Works out a kind's report, as the HTTP API answers it.
  required final Future<Map<String, dynamic>> Function(MacStatusKind kind)
  _readReport,
}) {
  static const _roundInterval = Duration(minutes: 5);

  /// A deploy's console notes a job update for each line, so those within this
  /// time of the first are published together.
  static const _noteDelay = Duration(seconds: 2);

  static const _sameJson = DeepCollectionEquality();

  /// Whether each kind being worked out was, in the end.
  final Map<MacStatusKind, Future<bool>> _underWay = {};
  final Map<MacStatusKind, Timer> _noted = {};
  Timer? _rounds;
  var _isStopped = false;

  /// Publishes every kind now and then every 5 minutes, until [stop].
  void start() {
    if (_isStopped || _rounds != null) return;
    _rounds = Timer.periodic(_roundInterval, (_) => unawaited(_publishAll()));
    unawaited(_publishAll());
  }

  /// Nothing is written from here on, also of what is being worked out, so that
  /// the database can be closed.
  void stop() {
    _isStopped = true;
    _rounds?.cancel();
    for (final noted in _noted.values) {
      noted.cancel();
    }
    _noted.clear();
  }

  /// One after another: several of them run git in every repo.
  Future<void> _publishAll() async {
    for (final kind in MacStatusKind.values) {
      if (_isStopped) return;
      await refresh(kind);
    }
  }

  /// Publishes [kind] shortly, because it has changed.
  void noteChange(MacStatusKind kind) {
    if (_isStopped) return;
    _noted[kind] ??= Timer(_noteDelay, () async {
      _noted.remove(kind);
      // One under way may have read what it reports before the change.
      await _underWay[kind];
      await refresh(kind);
    });
  }

  /// Works [kind] out and writes it if it changed. Whoever asks while it is
  /// being worked out shares that. Resolves to false, and never throws, when it
  /// could not be: its last row then stays.
  Future<bool> refresh(MacStatusKind kind) =>
      _underWay[kind] ??= _publish(kind).whenComplete(() {
        // Not returned: it is the future that this completes, which would wait
        // for itself.
        unawaited(_underWay.remove(kind));
      });

  Future<bool> _publish(MacStatusKind kind) async {
    try {
      final Map<String, dynamic> report = await _readReport(kind);
      if (_isStopped) return false;
      await _database.writeTransaction((transaction) async {
        if (kind == MacStatusKind.projects) {
          await _writeIcons(transaction, report);
        }
        await _writeReport(transaction, kind, report);
      });
      return true;
      // Errors too: one escaping a timer would end the daemon, and any deploy
      // it was running.
    } catch (error, stackTrace) {
      _log.warn('Could not publish ${kind.name}', error, stackTrace);
      return false;
    }
  }

  Future<void> _writeReport(
    SqliteWriteContext transaction,
    MacStatusKind kind,
    Map<String, dynamic> report,
  ) async {
    // The version is part of what a row says: after an update each is written
    // again, so that none still claims to be from an older Workbench.
    final Object? published = _without(
      kind.leftOut,
      WorkbenchVersion.stamped(report),
    );
    final publishedRow = await transaction.getOptional(
      'SELECT report FROM mac_status WHERE id = ?',
      [kind.name],
    );
    if (publishedRow?['report'] case final String lastPublished
        when _sameJson.equals(
          _meaningOf(kind, jsonDecode(lastPublished)),
          _meaningOf(kind, published),
        )) {
      return;
    }
    await transaction.upsert('mac_status', {
      'id': kind.name,
      'report': jsonEncode(published),
      'changed_at': clock.now().millisecondsSinceEpoch,
    });
  }

  Future<void> _writeIcons(
    SqliteWriteContext transaction,
    Map<String, dynamic> projectsReport,
  ) async {
    final Map<String, String> iconByProject = {
      for (final project
          in (projectsReport['projects'] as List<dynamic>)
              .cast<Map<String, dynamic>>())
        if (project[MacStatusKind.projectIconKey] case final String icon)
          project['projectId'] as String: icon,
    };
    final Map<String, String?> publishedIcons = {
      for (final iconRow in await transaction.getAll(
        'SELECT id, png_base64 FROM project_icons',
      ))
        iconRow['id'] as String: iconRow['png_base64'] as String?,
    };
    for (final projectId in publishedIcons.keys) {
      if (iconByProject.containsKey(projectId)) continue;
      await transaction.execute('DELETE FROM project_icons WHERE id = ?', [
        projectId,
      ]);
    }
    for (final MapEntry(key: projectId, value: icon) in iconByProject.entries) {
      if (publishedIcons[projectId] == icon) continue;
      await transaction.upsert('project_icons', {
        'id': projectId,
        'png_base64': icon,
      });
    }
  }

  static Object? _without(Set<String> keys, Object? json) => switch (json) {
    final Map<String, dynamic> fields => {
      for (final MapEntry(:key, :value) in fields.entries)
        if (!keys.contains(key)) key: _without(keys, value),
    },
    final List<dynamic> entries => [
      for (final entry in entries) _without(keys, entry),
    ],
    _ => json,
  };

  /// What is left of a report once what moves by itself is out of it.
  static Object? _meaningOf(MacStatusKind kind, Object? published) {
    Object? inFixedOrder(Object? json) => switch (json) {
      final Map<String, dynamic> fields => {
        for (final MapEntry(:key, :value) in fields.entries)
          key: value is List<dynamic> && kind.orderMovesByItself.contains(key)
              ? (value.map(jsonEncode).toList()..sort())
              : inFixedOrder(value),
      },
      final List<dynamic> entries => entries.map(inFixedOrder).toList(),
      _ => json,
    };
    return inFixedOrder(_without(kind.movesByItself, published));
  }
}
