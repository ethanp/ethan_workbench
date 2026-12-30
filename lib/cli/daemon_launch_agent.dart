import 'dart:io';

import 'package:path/path.dart' as path;

import '../tooling/homebrew_flutter.dart';
import 'workbench_package.dart';

/// The macOS LaunchAgent that keeps the workbench daemon running.
class DaemonLaunchAgent({
  required final WorkbenchPackage workbenchPackage,
  required final String homeDirectory,
}) {
  static const label = 'com.ethan.workbench.daemon';

  File get plistFile =>
      File(path.join(homeDirectory, 'Library', 'LaunchAgents', '$label.plist'));

  /// `AbandonProcessGroup` matters: without it launchd kills every process
  /// the daemon spawned, local runs included, whenever the daemon exits.
  ///
  /// `WORKBENCH_DEPLOY_WORKERS` lets two different apps build at once. Two
  /// iPhone deploys overlap only with `WORKBENCH_STAGED_DEPLOYS` as well, which
  /// installs from a copy of the build so that installs can take turns.
  String get plistContents {
    final logDirectory = workbenchPackage.logDirectory.path;
    return '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>WorkingDirectory</key>
  <string>${workbenchPackage.root.path}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${HomebrewFlutter.executable}</string>
    <string>test</string>
    <string>tool/workbench_daemon_harness.dart</string>
    <string>--reporter</string>
    <string>failures-only</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>/opt/homebrew/opt/ruby/bin:/opt/homebrew/share/flutter/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>LANG</key>
    <string>en_US.UTF-8</string>
    <key>LC_ALL</key>
    <string>en_US.UTF-8</string>
    <key>WORKBENCH_STAGED_DEPLOYS</key>
    <string>1</string>
    <key>WORKBENCH_DEPLOY_WORKERS</key>
    <string>2</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>AbandonProcessGroup</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${path.join(logDirectory, 'daemon.stdout.log')}</string>
  <key>StandardErrorPath</key>
  <string>${path.join(logDirectory, 'daemon.stderr.log')}</string>
</dict>
</plist>
''';
  }

  /// Writes the plist, replacing any earlier one. A loaded agent keeps its
  /// old definition until it is unloaded and loaded again.
  void install() {
    workbenchPackage.logDirectory.createSync(recursive: true);
    plistFile.parent.createSync(recursive: true);
    plistFile.writeAsStringSync(plistContents);
  }

  bool get isLoaded =>
      Process.runSync('launchctl', ['print', _serviceTarget]).exitCode == 0;

  /// Starts the agent, installing the plist first when it is missing.
  /// Returns launchctl's error text, or null when it started.
  ///
  /// A loaded agent is kickstarted in place: unloading and loading it again
  /// right away fails with "Bootstrap failed: 5" while launchd is still
  /// tearing the old one down.
  String? start() {
    if (!plistFile.existsSync()) install();
    final launchctlResult = isLoaded
        ? Process.runSync('launchctl', ['kickstart', _serviceTarget])
        : Process.runSync('launchctl', [
            'bootstrap',
            _guiDomain,
            plistFile.path,
          ]);
    if (launchctlResult.exitCode == 0) return null;
    return (launchctlResult.stderr as String).trim();
  }

  /// Unloads the agent and waits for launchd to finish: a start right after
  /// would otherwise kickstart the agent on its way out.
  Future<void> stop() async {
    Process.runSync('launchctl', ['bootout', _serviceTarget]);
    for (var attempt = 0; attempt < 40 && isLoaded; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  /// A daemon started by hand (not by this agent) survives unloading it;
  /// stops whichever workbench daemon harness holds [port].
  void killStrayDaemonListeners(int port) {
    final listeners = Process.runSync('lsof', [
      '-nP',
      '-iTCP:$port',
      '-sTCP:LISTEN',
      '-t',
    ]);
    for (final line in (listeners.stdout as String).split('\n')) {
      final listenerPid = int.tryParse(line.trim());
      if (listenerPid == null) continue;
      final command = Process.runSync('ps', [
        '-o',
        'command=',
        '-p',
        '$listenerPid',
      ]);
      if ((command.stdout as String).contains(
        'workbench_daemon_harness.dart',
      )) {
        Process.runSync('kill', ['$listenerPid']);
      }
    }
  }

  String get _guiDomain {
    final userId = Process.runSync('id', ['-u']).stdout as String;
    return 'gui/${userId.trim()}';
  }

  String get _serviceTarget => '$_guiDomain/$label';
}
