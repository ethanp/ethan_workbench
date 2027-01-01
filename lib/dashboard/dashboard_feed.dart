import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';

import '../deploy/deploy_trigger.dart';
import '../phone/deploy_http_client.dart';
import 'dashboard_report.dart';

const _log = ELogger('DashboardFeed');

/// The newest [DashboardReport], from the Mac, or while it sleeps the copy it
/// left on the home server. Read often only while the tab is on screen; hidden,
/// seldom enough for the tab's badge alone.
class DashboardFeed({
  required final DeployTrigger trigger,
  required final FeedbackService homeServer,
}) extends ChangeNotifier {
  static const _onScreenEvery = Duration(seconds: 30);
  static const _hiddenEvery = Duration(minutes: 5);

  Timer? _poll;
  bool _isOnScreen = false;
  bool _isDisposed = false;

  /// Null until the first read succeeds; kept when a later one fails.
  DashboardReport? get report => _report;
  DashboardReport? _report;

  /// Why the Mac did not answer the newest read; null when it did.
  Object? get macError => _macError;
  Object? _macError;

  /// The alerts raised and not dismissed, as the report orders them.
  List<DashboardAlert> get alerts => [
    for (final alert in _report?.alerts ?? const <DashboardAlert>[])
      if (!_isDismissed(alert)) alert,
  ];

  /// The alerts still raised that were dismissed.
  List<DashboardAlert> get dismissedAlerts => [
    for (final alert in _report?.alerts ?? const <DashboardAlert>[])
      if (_isDismissed(alert)) alert,
  ];

  List<AlertDismissal> _dismissals = const [];

  bool _isDismissed(DashboardAlert alert) =>
      _dismissals.any((dismissal) => dismissal.hides(alert));

  int get redAlertCount => alerts.where((alert) => alert.kind.isRed).length;

  /// Puts [alert] away on every device. Throws, leaving it shown, when the
  /// home server did not take it.
  Future<void> dismiss(DashboardAlert alert) => _changeDismissals(
    {'dismiss': alert.toJson()},
    meanwhile: [
      ..._dismissals,
      AlertDismissal(alert: alert, dismissedAt: clock.now()),
    ],
  );

  /// Brings a dismissed [alert] back. Throws, as [dismiss] does.
  Future<void> restore(DashboardAlert alert) => _changeDismissals(
    {'restore': alert.cause},
    meanwhile: [
      for (final dismissal in _dismissals)
        if (dismissal.alert.cause != alert.cause) dismissal,
    ],
  );

  /// Shows [meanwhile] at once, so the line moves under the press.
  Future<void> _changeDismissals(
    Map<String, Object?> change, {
    required List<AlertDismissal> meanwhile,
  }) async {
    final List<AlertDismissal> before = _dismissals;
    _dismissals = meanwhile;
    notifyListeners();
    try {
      await _readDismissals(change);
    } on Exception {
      _dismissals = before;
      if (!_isDisposed) notifyListeners();
      rethrow;
    }
  }

  /// Reads what is dismissed, first applying [change] if there is one.
  Future<void> _readDismissals([Map<String, Object?>? change]) async {
    final Object? answer = jsonDecode(
      (await homeServer.request(
        change == null ? 'GET' : 'PUT',
        '/dashboard-dismissals',
        body: change == null ? null : jsonEncode(change),
      )).body,
    );
    _dismissals = [
      for (final dismissal
          in (answer as Map<String, dynamic>)['dismissals'] as List<dynamic>)
        AlertDismissal.fromJson(dismissal as Map<String, dynamic>),
    ];
    if (!_isDisposed) notifyListeners();
  }

  /// Without the home server what is dismissed stays as last read.
  Future<void> _refreshDismissals() async {
    try {
      await _readDismissals();
    } on Exception catch (error, stackTrace) {
      _log.warn('Could not read what is dismissed', error, stackTrace);
    }
  }

  /// When the Dashboard was looked at before this visit, on any device. Null
  /// through the first visit, and until the home server says.
  DateTime? get lastLookMark => _lastLookMark;
  DateTime? _lastLookMark;

  /// Reads [lastLookMark]; with [isLook], also records that the Dashboard has
  /// now been looked at. Without the home server the mark stays as last read.
  Future<void> readLastLook({bool isLook = false}) async {
    try {
      final Object? answer = jsonDecode(
        (await homeServer.request(
          isLook ? 'PUT' : 'GET',
          '/dashboard-look',
        )).body,
      );
      _lastLookMark = DateTime.tryParse(
        (answer as Map<String, dynamic>)['mark'] as String? ?? '',
      )?.toLocal();
    } on Exception catch (error, stackTrace) {
      _log.warn(
        'Could not read when the Dashboard was looked at',
        error,
        stackTrace,
      );
      return;
    }
    if (!_isDisposed) notifyListeners();
  }

  /// The red kinds switched off for the phone; null until the home server says.
  Set<AlertKind>? get mutedOnPhone => _mutedOnPhone;
  Set<AlertKind>? _mutedOnPhone;

  Future<void> switchPhoneAlerts(AlertKind kind, {required bool isOn}) async {
    final Set<AlertKind> muted = {...?_mutedOnPhone};
    isOn ? muted.remove(kind) : muted.add(kind);
    await _phoneAlerts({
      'muted': [for (final each in muted) each.name],
    });
  }

  /// Has red alerts pushed to the iPhone that [deviceToken] reaches.
  Future<void> registerPhone(String deviceToken) =>
      _phoneAlerts({'deviceToken': deviceToken});

  /// Reads the switches, first applying [change] if there is one. Without the
  /// home server they stay as they were.
  Future<void> _phoneAlerts([Map<String, Object?>? change]) async {
    try {
      final Object? answer = jsonDecode(
        (await homeServer.request(
          change == null ? 'GET' : 'PUT',
          '/phone-alerts',
          body: change == null ? null : jsonEncode(change),
        )).body,
      );
      _mutedOnPhone = {
        for (final name
            in (answer as Map<String, dynamic>)['muted'] as List<dynamic>)
          AlertKind.values.byName(name as String),
      };
    } on Exception catch (error, stackTrace) {
      _log.warn('Could not reach the phone alerts', error, stackTrace);
      return;
    }
    if (!_isDisposed) notifyListeners();
  }

  Future<void> switchSelfImprovement(bool isOn) async {
    try {
      await trigger.switchSelfImprovement!(isOn);
    } on Exception catch (error, stackTrace) {
      _log.warn('Could not switch Improve itself', error, stackTrace);
      return;
    }
    await load();
  }

  set isOnScreen(bool isOnScreen) {
    if (isOnScreen == _isOnScreen && _poll != null) return;
    _isOnScreen = isOnScreen;
    _poll?.cancel();
    _poll = Timer.periodic(
      isOnScreen ? _onScreenEvery : _hiddenEvery,
      (_) => unawaited(load()),
    );
    // A provider of a listener may be building, so nothing is told yet.
    if (isOnScreen || _report == null) unawaited(load());
    if (isOnScreen) unawaited(_phoneAlerts());
  }

  Future<void> load() async {
    final Future<DashboardReport> Function()? fetch = trigger.fetchDashboard;
    if (fetch == null) return;
    // Before the report, so that a dismissed alert is not shown for a moment.
    await _refreshDismissals();
    try {
      _report = await fetch();
      _macError = null;
    } on ServerRequestException catch (error) {
      if (error.isUnauthorized) {
        _poll?.cancel();
        await trigger.onUnauthorized?.call();
        return;
      }
      await _readHomeServerCopy(error);
    } on Exception catch (error) {
      await _readHomeServerCopy(error);
    }
    if (!_isDisposed) notifyListeners();
  }

  Future<void> _readHomeServerCopy(Object macError) async {
    _macError = macError;
    try {
      final Object? saved = (jsonDecode(
        (await homeServer.request('GET', '/dashboard-snapshot')).body,
      ) as Map<String, dynamic>)['report'];
      if (saved == null) return;
      final copy = DashboardReport.fromJson(saved as Map<String, dynamic>);
      if (_report == null || !copy.readAt.isBefore(_report!.readAt)) {
        _report = copy;
      }
    } on Exception {
      // The Mac's error is what the screen says.
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _poll?.cancel();
    super.dispose();
  }
}
