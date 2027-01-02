import 'package:flutter/services.dart';

import 'workbench_version.dart';

/// The version this app was built as: `deploy.rb` stamps it as the build number.
abstract final class BundleVersion() {
  static const _channel = MethodChannel('workbench/bundle_version');

  /// Null under `flutter run`, which stamps none.
  static Future<WorkbenchVersion?> read() async {
    try {
      return WorkbenchVersion.tryParse(
        await _channel.invokeMethod<String>('buildNumber'),
      );
    } on MissingPluginException {
      // Not worth failing to start for: the version is then not known.
      return null;
    }
  }
}
