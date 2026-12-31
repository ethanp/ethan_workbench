import 'command_evidence.dart';
import 'hook_reply.dart';

/// Claude Code PreToolUse hook on Bash: refuses a bare `flutter test` or
/// `node --test`, which takes no test slot and leaves no time on record, and
/// says what to run instead. Only a session's own commands reach it: what the
/// runner and the release train start does not.
class const TestRunnerHook({required final String runnerPath}) {
  /// Options may stand before the word that makes it a test run. Asking for
  /// help runs none.
  static final _bareTestRun = commandMatching(
    r'(?:\S*flutter(?:\s+-[\w-]+(?:=\S+)?)*\s+test'
    r'|(?:\S*/)?node(?:\s+-[\w-]+(?:=\S+)?)*\s+--test)'
    r'(?![\w-])(?![^;&|\n]*\s(?:--help|-h)(?![\w-]))',
  );

  HookReply hear(Map<String, dynamic> event) {
    final String script =
        (event['tool_input'] as Map<String, dynamic>?)?['command'] as String? ??
        '';
    if (!_bareTestRun.hasMatch(ShellCommand(script).programs)) {
      return const HookReply();
    }
    return HookReply(
      output: {
        'hookSpecificOutput': {
          'hookEventName': 'PreToolUse',
          'permissionDecision': 'deny',
          'permissionDecisionReason':
              'Run tests through the timing script, which queues for a test '
              'slot and records how long they took. From the package folder, '
              'put `$runnerPath` in place of `flutter test` or `node --test` '
              'and keep the arguments (--name, --update-goldens, '
              '--test-name-pattern and the rest are passed on). For node tests '
              'in files not ending .mjs, .cjs or .js, or with no file named, '
              'add --node.',
        },
      },
    );
  }
}
