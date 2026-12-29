import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:material_ui/material_ui.dart';

/// The Workbench installed in Applications that this process was opened from. A
/// deploy replaces it on disk and leaves the open one running.
class const InstalledMacApp._({required final String _bundlePath}) {
  /// Null on the phone and in a local run, which reopening would cut off from
  /// `flutter run`.
  static InstalledMacApp? get running {
    if (!Platform.isMacOS) return null;
    final RegExpMatch? bundle = RegExp(r'^/Applications/[^/]+\.app(?=/)')
        .firstMatch(Platform.resolvedExecutable);
    return bundle == null ? null : InstalledMacApp._(bundlePath: bundle[0]!);
  }

  /// Quits this process and opens what is installed now.
  Future<void> reopen() async {
    // `open` only brings the old one forward while it still runs, so something
    // that outlives it has to wait for it to be gone.
    await Process.start('/bin/sh', [
      '-c',
      r'while kill -0 "$0" 2>/dev/null; do sleep 0.1; done; exec open "$1"',
      '$pid',
      _bundlePath,
    ], mode: ProcessStartMode.detached);
    await WidgetsBinding.instance.exitApplication(AppExitType.required);
  }
}
