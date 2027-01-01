import 'package:flutter/services.dart';

/// The iPhone's side of phone alerts, answered by `AppDelegate`. Where nothing
/// answers (a test, the Mac) there is no token and nothing was pressed.
class PhoneNotifications() {
  static const _channel = MethodChannel('workbench/phone_alerts');

  /// Asks to show notifications, once, and returns the token Apple push reaches
  /// this app by; null when the user said no or Apple gave none.
  Future<String?> register() => _answer('register');

  /// Calls [onAlertOpened] for each notification pressed from now on, and once
  /// if one had launched the app.
  Future<void> listen(VoidCallback onAlertOpened) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'alertOpened') return;
      await _answer('takeOpenedCause');
      onAlertOpened();
    });
    if (await _answer('takeOpenedCause') != null) onAlertOpened();
  }

  Future<String?> _answer(String method) async {
    try {
      return await _channel.invokeMethod<String>(method);
    } on MissingPluginException {
      return null;
    }
  }
}
