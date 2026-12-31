@Timeout.none
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/cli/daemon_launch_agent.dart';
import 'package:workbench/cli/workbench_package.dart';
import 'package:workbench/server/daemon_code.dart';

/// Only for a LaunchAgent installed when the daemon ran as this Flutter test:
/// launchd keeps starting that definition until the agent is loaded anew, so
/// this compiles the daemon and loads the new one. Once the Mac's LaunchAgent
/// runs `scripts/workbench-daemon`, this can go.
void main() {
  test(
    'moves the LaunchAgent to the compiled daemon',
    () async {
      final workbenchPackage = WorkbenchPackage.locate();
      final String? compileError = await DaemonCode(workbenchPackage.root.path)
          .compileProblem(onCompilerLine: stdout.writeln);
      if (compileError != null) fail(compileError);
      final launchAgent = DaemonLaunchAgent(
        workbenchPackage: workbenchPackage,
        homeDirectory: Platform.environment['HOME']!,
      )..install();
      final String userId = (Process.runSync('id', ['-u']).stdout as String)
          .trim();
      // Unloading the agent ends this process, so another one, in its own
      // session, does both halves.
      await Process.start('/bin/sh', [
        '-c',
        r'launchctl bootout "gui/$1/$2"; '
            r'while launchctl print "gui/$1/$2" >/dev/null 2>&1; do sleep 0.25; done; '
            r'launchctl bootstrap "gui/$1" "$3"',
        'sh',
        userId,
        DaemonLaunchAgent.label,
        launchAgent.plistFile.path,
      ], mode: ProcessStartMode.detached);
      // Held here until launchd ends this, so that it does not start it again.
      await Future<void>.delayed(const Duration(minutes: 1));
    },
    // A daemon still running as this test checks, before it restarts, that the
    // checkout compiles by running it with this set. That must move nothing.
    skip: const bool.fromEnvironment('WORKBENCH_COMPILE_ONLY'),
  );
}
