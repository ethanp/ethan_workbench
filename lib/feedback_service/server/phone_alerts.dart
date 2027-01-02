import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import '../../dashboard/dashboard_report.dart';
import 'apple_push.dart';
import '../../version_skew/known_names.dart';

/// What is kept across restarts, so that one cause is sent once.
class _PhoneAlertsRecord({
  /// Device tokens, each with the environment that last took one.
  required final Map<String, ApnsEnvironment?> devices,
  required final Set<AlertKind> mutedKinds,

  /// The notification that told of each cause still raised; empty once it was
  /// dismissed, so that bringing it back does not send it again.
  required final Map<String, String> notificationByCause,

  /// Why the newest send failed, and the key it was sent with.
  var String? sendProblem,
  var String? failedKeyId,
}) {
  factory fromJson(Map<String, dynamic> json) => _PhoneAlertsRecord(
    devices: {
      for (final MapEntry(:key, :value)
          in (json['devices'] as Map<String, dynamic>? ?? const {}).entries)
        key: ApnsEnvironment.values.namedOrNull(value),
    },
    mutedKinds: {
      for (final name in json['muted'] as List<dynamic>? ?? const [])
        ?AlertKind.values.namedOrNull(name),
    },
    notificationByCause: {
      ...(json['notified'] as Map<String, dynamic>? ?? const {})
          .cast<String, String>(),
    },
    sendProblem: json['sendProblem'] as String?,
    failedKeyId: json['failedKeyId'] as String?,
  );

  Map<String, Object?> toJson() => {
    'devices': {
      for (final MapEntry(:key, :value) in devices.entries) key: value?.name,
    },
    'muted': [for (final kind in mutedKinds) kind.name],
    'notified': notificationByCause,
    'sendProblem': sendProblem,
    'failedKeyId': failedKeyId,
  };
}

/// Decides what reaches the phone: each red alert once, several at once as one
/// notification, withdrawn once every cause it told of has cleared.
class PhoneAlerts({
  required final String folder,
  required final ApplePush applePush,
  required final void Function(String line) log,
}) {
  static const _causesNamed = 4;
  static const _lineLength = 140;

  /// Settles when the latest change has been written.
  Future<void> _changes = Future.value();

  File get _recordFile => File(path.join(folder, 'phone-alerts.json'));

  Future<Set<AlertKind>> mutedKinds() async => (await _read()).mutedKinds;

  Future<void> mute(Set<AlertKind> kinds) => _change((record) async {
    record.mutedKinds
      ..clear()
      ..addAll(kinds);
  });

  Future<void> registerDevice(String deviceToken) => _change((record) async {
    record.devices.putIfAbsent(deviceToken, () => null);
  });

  /// Has [causes] sent again if they are still raised, as a new happening of
  /// each.
  Future<void> forget(Set<String> causes) => _change((record) async {
    record.notificationByCause.removeWhere(
      (cause, _) => causes.contains(cause),
    );
  });

  /// Takes every alert now raised, pushes what is new and withdraws what has
  /// cleared or is [dismissed]. Returns why the phone cannot be reached, or
  /// null.
  Future<String?> deliver(
    List<DashboardAlert> alerts, {
    Set<String> dismissed = const {},
  }) async {
    String? problem;
    await _change((record) async {
      problem = await _deliver(record, alerts, dismissed);
    });
    return problem;
  }

  Future<String?> _deliver(
    _PhoneAlertsRecord record,
    List<DashboardAlert> alerts,
    Set<String> dismissed,
  ) async {
    final Set<String> raised = {for (final alert in alerts) alert.cause};
    final Set<String> cleared = {};
    // Notifications that told of something just dismissed.
    final Set<String> thinned = {};
    for (final MapEntry(key: cause, value: id) in [
      ...record.notificationByCause.entries,
    ]) {
      if (!raised.contains(cause)) {
        cleared.add(id);
        record.notificationByCause.remove(cause);
      } else if (dismissed.contains(cause) && id.isNotEmpty) {
        cleared.add(id);
        thinned.add(id);
        record.notificationByCause[cause] = '';
      }
    }
    cleared
      ..remove('')
      ..removeAll(record.notificationByCause.values);

    if (record.devices.isEmpty) return null;
    final ApnsKey? key = await applePush.key();
    if (key == null) return 'There is no APNs key on the home server';
    if (key.id != record.failedKeyId) record.sendProblem = null;

    if (cleared.isNotEmpty) {
      await _push(
        record,
        key,
        headers: {'apns-push-type': 'background', 'apns-priority': '5'},
        payload: {
          'aps': {'content-available': 1},
          'withdraw': [...cleared],
        },
      );
    }
    // One still telling of others is replaced, quietly, by one without what
    // was dismissed.
    for (final id in thinned.difference(cleared)) {
      final List<DashboardAlert> left = [
        for (final alert in alerts)
          if (record.notificationByCause[alert.cause] == id) alert,
      ];
      if (left.isEmpty) continue;
      await _push(
        record,
        key,
        headers: {
          'apns-push-type': 'alert',
          'apns-priority': '5',
          'apns-collapse-id': id,
        },
        payload: {
          'aps': {'alert': _words(left)},
          'cause': left.first.cause,
        },
      );
    }
    final List<DashboardAlert> unsent = [
      for (final alert in alerts)
        if (alert.isRed &&
            !dismissed.contains(alert.cause) &&
            alert.cause != DashboardAlert.phonePushCause &&
            !record.mutedKinds.contains(alert.kind) &&
            !record.notificationByCause.containsKey(alert.cause))
          alert,
    ];
    if (unsent.isEmpty) return record.sendProblem;

    // A collapse id may be 64 bytes at most.
    final String notificationId = sha256
        .convert(utf8.encode(unsent.map((alert) => alert.cause).join('\n')))
        .toString()
        .substring(0, 32);
    final bool isDelivered = await _push(
      record,
      key,
      headers: {
        'apns-push-type': 'alert',
        'apns-priority': '10',
        'apns-collapse-id': notificationId,
      },
      payload: {
        'aps': {'alert': _words(unsent), 'sound': 'default'},
        'cause': unsent.first.cause,
      },
    );
    if (isDelivered) {
      for (final alert in unsent) {
        record.notificationByCause[alert.cause] = notificationId;
      }
    }
    return record.sendProblem;
  }

  /// Whether any phone took it.
  Future<bool> _push(
    _PhoneAlertsRecord record,
    ApnsKey key, {
    required Map<String, String> headers,
    required Map<String, Object?> payload,
  }) async {
    var isDelivered = false;
    for (final MapEntry(key: deviceToken, value: environment) in [
      ...record.devices.entries,
    ]) {
      final PushOutcome outcome = await applePush.send(
        key: key,
        deviceToken: deviceToken,
        knownEnvironment: environment,
        headers: headers,
        payload: payload,
      );
      if (outcome.isDeviceGone) record.devices.remove(deviceToken);
      if (outcome.deliveredTo != null) {
        record.devices[deviceToken] = outcome.deliveredTo;
        record.sendProblem = null;
        isDelivered = true;
      }
      if (outcome.problem != null) {
        log('Phone alert not sent: ${outcome.problem}');
        record.sendProblem = outcome.problem;
        record.failedKeyId = key.id;
      }
    }
    return isDelivered;
  }

  /// One line of what, which app and why for each.
  Map<String, String> _words(List<DashboardAlert> alerts) {
    String line(String text) {
      final String first = text.split('\n').first;
      return first.length <= _lineLength
          ? first
          : '${first.substring(0, _lineLength - 3)}...';
    }

    if (alerts.length == 1) {
      return {
        'title': line('${alerts.single.kind.label}: ${alerts.single.title}'),
        'body': line(alerts.single.detail),
      };
    }
    return {
      'title': '${alerts.length} alerts',
      'body': [
        for (final alert in alerts.take(_causesNamed))
          line('${alert.kind.label}: ${alert.title}'),
        if (alerts.length > _causesNamed)
          'and ${alerts.length - _causesNamed} more',
      ].join('\n'),
    };
  }

  Future<_PhoneAlertsRecord> _read() async => _PhoneAlertsRecord.fromJson(
    await _recordFile.exists()
        ? jsonDecode(await _recordFile.readAsString()) as Map<String, dynamic>
        : const {},
  );

  /// One change at a time, so that two reports do not both send a cause.
  Future<void> _change(Future<void> Function(_PhoneAlertsRecord record) apply) {
    final Future<void> changed = _changes.then((_) async {
      final _PhoneAlertsRecord record = await _read();
      await apply(record);
      await Directory(folder).create(recursive: true);
      await File('${_recordFile.path}.writing')
          .writeAsString(jsonEncode(record.toJson()));
      await File('${_recordFile.path}.writing').rename(_recordFile.path);
    });
    _changes = changed.then((_) {}, onError: (_) {});
    return changed;
  }
}
