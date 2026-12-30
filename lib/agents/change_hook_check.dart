import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

/// Whether Claude Code still notes what sessions change. Without this, a hook
/// that was removed or broke would look the same as nobody changing anything.
class ChangeHookCheck({
  /// `~/.claude`.
  required final String claudeFolder,
}) {
  static const _installer = 'agent_work/install-record-change-hook.sh';
  static const _hookFileName = 'record_change_hook.mjs';
  static const _events = ['PostToolUse', 'PostToolUseFailure'];

  /// Trying the hook starts a process, so its result is kept this long.
  static const _trialKeptFor = Duration(minutes: 10);

  String? _triedCommand;
  DateTime? _triedAt;
  bool _trialWorked = false;

  /// Null when changes are being noted.
  Future<String?> reasonChangesAreNotRecorded() async {
    final Map<String, dynamic> settings;
    try {
      settings = jsonDecode(
        await File(path.join(claudeFolder, 'settings.json')).readAsString(),
      ) as Map<String, dynamic>;
    } catch (_) {
      return 'Claude Code\'s settings could not be read.';
    }
    if (settings['disableAllHooks'] == true) {
      return 'Hooks are turned off in Claude Code\'s settings.';
    }
    final List<String?> commands = [
      for (final event in _events) _hookCommandFor(event, settings),
    ];
    if (commands.contains(null)) {
      return 'The hook is not in Claude Code\'s settings. Run $_installer.';
    }
    for (final command in commands.nonNulls.toSet()) {
      if (!await _works(command)) {
        return 'The hook fails when it runs. Run $_installer.';
      }
    }
    return null;
  }

  String? _hookCommandFor(String event, Map<String, dynamic> settings) {
    if (settings['hooks'] case final Map<String, dynamic> hooks) {
      for (final group in hooks[event] as List<dynamic>? ?? const []) {
        for (final hook
            in (group as Map<String, dynamic>)['hooks'] as List<dynamic>) {
          final Object? command = (hook as Map<String, dynamic>)['command'];
          if (command is String && command.endsWith(_hookFileName)) {
            return command;
          }
        }
      }
    }
    return null;
  }

  Future<bool> _works(String command) async {
    final DateTime? triedAt = _triedAt;
    if (command == _triedCommand &&
        triedAt != null &&
        DateTime.now().difference(triedAt) < _trialKeptFor) {
      return _trialWorked;
    }
    _trialWorked = await _notesATrialCall(command);
    _triedCommand = command;
    _triedAt = DateTime.now();
    return _trialWorked;
  }

  /// Runs it as Claude Code would, with a home folder of its own so that the
  /// trial is not mistaken for a session.
  Future<bool> _notesATrialCall(String command) async {
    final Directory trialHome = await Directory.systemTemp.createTemp(
      'change_hook_trial_',
    );
    try {
      final Process hook = await Process.start(
        '/bin/sh',
        ['-c', command],
        environment: {'HOME': trialHome.path},
      );
      hook.stdin.write(
        jsonEncode({
          'session_id': 'trial',
          'cwd': trialHome.path,
          'tool_name': 'Bash',
          'tool_input': <String, Object?>{},
        }),
      );
      // A command that cannot start closes its input before this is written.
      await hook.stdin.close().catchError((_) {});
      final int exitCode = await hook.exitCode.timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          hook.kill();
          return -1;
        },
      );
      return exitCode == 0 &&
          File(
            path.join(trialHome.path, '.claude', 'agent-work', 'trial.jsonl'),
          ).existsSync();
    } on ProcessException {
      return false;
    } finally {
      await trialHome.delete(recursive: true);
    }
  }
}
