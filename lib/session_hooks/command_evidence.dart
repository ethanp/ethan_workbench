// What a finished command proves, read from the command and its output. The
// change record hook uses it for every session on this Mac, and the progress
// hook for those that work on feedback.

/// Where a program's name is the command being run, not an argument to another.
const _commandStart =
    r'(?:^|[;&|({]|\b(?:then|do)\b)[ \t]*(?:(?:\w+=\S*|env|time|nohup|timeout \S+)\s+)*';

RegExp commandMatching(String program) =>
    RegExp('$_commandStart$program', multiLine: true);

/// `agent_work/timed_test_run.mjs` is what sessions opened before the runner was
/// Dart still run.
final _testCommand = commandMatching(
  r'(?:\S*flutter\s+test|node\s+--test|\S*scripts/timed_test|node\s+\S*timed_test_run\.mjs)(?![\w-])',
);
final _commitCommand = commandMatching(
  r'git(?:\s+-[Cc]\s+\S+)*\s+commit(?![\w-])',
);
final _deployResultCommand = commandMatching(
  r'\S*workbench\s+(?:deploy|job)(?![\w-])',
);
const _deployTools = ['mcp__workbench__deploy', 'mcp__workbench__job'];

/// A test run a command's output shows.
class const ShownTestRun({
  required final bool hasPassed,

  /// How many passed, when it says.
  final int? count,
});

/// A finished deploy a command's output shows.
class const ShownInstall({
  required final String apps,
  required final bool onPhone,
}) {
  Map<String, Object> toJson() => {'apps': apps, 'onPhone': onPhone};
}

/// One shell command, as a tool call gave it.
class ShellCommand(final String script) {
  /// The script without heredoc bodies, quoted text and comments, which only
  /// mention programs.
  late final String programs = script
      .replaceAllMapped(
        RegExp(r'''<<-?\s*(['"]?)(\w+)\1(.*)\n[\s\S]*?\n\s*\2(?=\s|$)'''),
        (match) => match[3]!,
      )
      .replaceAll(
        RegExp(r'''\x27[^\x27]*\x27|"(?:\\.|[^"\\])*"|(?<![^\s;])#.*'''),
        'Q',
      );

  bool get isTestRun => _testCommand.hasMatch(programs);

  /// Piped on, a commit's success is hidden.
  bool get hasCommit =>
      _commitCommand.hasMatch(programs) &&
      !RegExp(
        '${_commitCommand.pattern}'
        r'[^\n;]*(?<!\|)\|(?!\|)',
        multiLine: true,
      ).hasMatch(programs);

  /// The test run [output] shows, or null when it shows none.
  ShownTestRun? testRunShownBy(String output) {
    if (!isTestRun) return null;
    final bool hasFailed = RegExp(
      r'Some tests failed|^(?:#|ℹ) fail [1-9]',
      multiLine: true,
    ).hasMatch(output);
    final bool hasPassed = RegExp(
      r'All tests passed!|^(?:#|ℹ) fail 0$',
      multiLine: true,
    ).hasMatch(output);
    // A filter may have cut the verdict off; then nothing is proven either way.
    if (!hasFailed && !hasPassed) return null;
    // One command may run several suites, some of them parts of another.
    final counts = [
      for (final match in RegExp(
        r'^(?:#|ℹ) pass (\d+)|\+(\d+)(?: ~\d+)?: All tests passed!',
        multiLine: true,
      ).allMatches(output))
        int.parse(match[1] ?? match[2]!),
    ];
    return ShownTestRun(
      hasPassed: !hasFailed,
      count: hasFailed || counts.isEmpty
          ? null
          : counts.reduce((most, count) => count > most ? count : most),
    );
  }
}

/// The text a tool gave back, whichever shape its response has.
String toolOutputText(Object? response) => switch (response) {
  final String text => text,
  {'stdout': final Object? printed} =>
    '$printed\n${(response as Map)['stderr'] ?? ''}',
  _ => [
    for (final block in switch (response) {
      {'content': final List<dynamic> content} => content,
      final List<dynamic> blocks => blocks,
      _ => [response],
    })
      if (block case {'text': final String text}) text else '',
  ].join('\n'),
};

/// The installs the output of a deploy shows to have finished, whatever the call
/// asked for: a job names its app and platform when queued or looked up, and
/// only its own `succeeded` line proves it.
List<ShownInstall> installsShownBy(
  String tool,
  ShellCommand? command,
  String output,
) {
  if (!_deployTools.contains(tool) &&
      !(command != null && _deployResultCommand.hasMatch(command.programs))) {
    return const [];
  }
  final jobs = {
    for (final match in RegExp(
      r'^(\S+)\t(\S+)\t(ios|macos)\t\w+$',
      multiLine: true,
    ).allMatches(output))
      match[1]!: ShownInstall(apps: match[2]!, onPhone: match[3] == 'ios'),
  };
  final succeededIds = {
    for (final match in RegExp(
      r'^(\S+)\t(?:\S+\t(?:ios|macos)\t)?succeeded$',
      multiLine: true,
    ).allMatches(output))
      match[1]!,
  };
  return [for (final jobId in succeededIds) ?jobs[jobId]];
}
