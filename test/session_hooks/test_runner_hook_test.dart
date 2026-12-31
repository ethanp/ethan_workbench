import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/session_hooks/test_runner_hook.dart';

void main() {
  const hook = TestRunnerHook(runnerPath: '/workbench/scripts/timed_test');
  Map<String, Object?>? answerTo(String command) => hook.hear({
    'tool_input': {'command': command},
  }).output;

  test('a bare test run is refused, saying what to run instead', () {
    for (final command in [
      'flutter test',
      'cd Flutter/books && flutter test test/a_test.dart --name "x" | tail -5',
      'RENDER_DIR=/tmp timeout 90 /opt/homebrew/bin/flutter test --update-goldens',
      'flutter --no-version-check test',
      'node --test',
      '/opt/homebrew/bin/node --import=tsx --test a.test.ts',
      'git status; node --test --test-name-pattern x a.test.mjs',
    ]) {
      expect(
        answerTo(command)?['hookSpecificOutput'],
        allOf(
          containsPair('permissionDecision', 'deny'),
          containsPair(
            'permissionDecisionReason',
            contains('/workbench/scripts/timed_test'),
          ),
        ),
        reason: command,
      );
    }
  });

  test('the runner, and what only mentions a test run, pass', () {
    for (final command in [
      'Flutter/workbench/scripts/timed_test test/a_test.dart',
      'rg "flutter test" .',
      'git commit -m "Refuse a bare node --test"',
      'echo ok # flutter test',
      'flutter test --help',
      'flutter analyze',
      'node build.mjs --test',
      "cat <<'END'\nflutter test\nEND",
    ]) {
      expect(answerTo(command), isNull, reason: command);
    }
  });
}
