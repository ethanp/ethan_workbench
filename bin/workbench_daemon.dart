import 'dart:io';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/cli/workbench_daemon_process.dart';
import 'package:workbench/cli/workbench_package.dart';
import 'package:workbench/version_skew/workbench_version.dart';

/// The Workbench daemon, compiled and run by `scripts/workbench-daemon`. Start
/// it with `scripts/workbench daemon start`.
Future<void> main() async {
  WorkbenchVersion.running = WorkbenchVersion.ofCompiledProgram();
  final Directory packageRoot = WorkbenchPackage.locate().root;
  // The app's `.env` over the values every synced app shares, as the app
  // itself loads them.
  loadEnvFiles([
    File(path.join(packageRoot.parent.path, 'ethan_sync', 'home_server.env')),
    File(path.join(packageRoot.path, '.env')),
  ]);
  await WorkbenchDaemonProcess.runUntilSignal();
  await stdout.flush();
  // The signal watchers and idle connections would keep the program running.
  exit(0);
}
