import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/server/daemon_code.dart';

void main() {
  final String workbench = Directory.current.path;
  Future<bool> daemonRuns(String file) =>
      DaemonCode(workbench)
          .runsAnyOf([path.normalize(path.join(workbench, file))]);

  test(
    'what the daemon imports, shared packages included, is its code',
    () async {
      expect(await daemonRuns('lib/server/deploy_server.dart'), isTrue);
      expect(await daemonRuns('lib/agents/deploy_requests.dart'), isTrue);
      expect(await daemonRuns('tool/workbench_daemon_harness.dart'), isTrue);
      expect(await daemonRuns('../ethan_utils/lib/ethan_utils.dart'), isTrue);
      expect(await daemonRuns('pubspec.lock'), isTrue);
      expect(await daemonRuns('../ethan_sync/pubspec.yaml'), isTrue);
    },
  );

  test('docs, tests, screens and native files are not', () async {
    expect(await daemonRuns('README.md'), isFalse);
    expect(await daemonRuns('test/daemon_code_test.dart'), isFalse);
    expect(await daemonRuns('lib/factory/factory_screen.dart'), isFalse);
    expect(await daemonRuns('ios/Runner/AppDelegate.swift'), isFalse);
    expect(await daemonRuns('lib/removed_long_ago.dart'), isFalse);
  });
}
