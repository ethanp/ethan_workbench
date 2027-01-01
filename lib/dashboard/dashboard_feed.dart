import 'dart:async';
import 'dart:convert';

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

  int get redAlertCount => _report?.redAlertCount ?? 0;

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
