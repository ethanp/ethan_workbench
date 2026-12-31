import 'dart:convert';
import 'dart:io';

/// What a command that did not exit with 0 printed.
class const GitFailure(
  final String command,
  final int exitCode,
  final String stderr,
) implements Exception {
  @override
  String toString() => '$command failed with $exitCode: $stderr';
}

/// Git run in one checkout. Hooks stay off: they are written for the checkouts
/// under `Active/` and may act on more than the repo.
class const GitCheckout(
  final String folder, {
  final Map<String, String>? environment,
}) {
  List<String> _arguments(List<String> arguments) => [
    '-C',
    folder,
    '--no-optional-locks',
    '-c',
    'core.hooksPath=/dev/null',
    ...arguments,
  ];

  /// The text of [file], by its path in the repo, as [revision] committed it,
  /// or null when it has none. Blocks while git reads it.
  String? committedText(String revision, String file) {
    final ProcessResult git = Process.runSync(
      'git',
      _arguments(['show', '$revision:$file']),
      stdoutEncoding: utf8,
    );
    return git.exitCode == 0 ? git.stdout as String : null;
  }

  /// Resolves to what it printed, without the trailing newline. Throws
  /// [GitFailure] when it fails.
  Future<String> run(List<String> arguments) async {
    final ProcessResult git = await Process.run(
      'git',
      _arguments(arguments),
      environment: environment,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (git.exitCode == 0) return (git.stdout as String).trimRight();
    throw GitFailure(
      'git ${arguments.join(' ')}',
      git.exitCode,
      (git.stderr as String).trim(),
    );
  }

  /// A command whose output is split at NUL, as `-z` prints it.
  Future<List<String>> paths(List<String> arguments) async =>
      (await run(arguments))
          .split('\x00')
          .where((each) => each.isNotEmpty)
          .toList();

  /// The files with edits that are not committed, by their path in the repo.
  Future<List<String>> pendingFiles() async => [
    for (final line in await paths([
      'status',
      '--porcelain',
      '-z',
      '--no-renames',
      '--untracked-files=all',
    ]))
      line.substring(3),
  ];

  /// The bytes of a file as [revision] has it, or null.
  Future<List<int>?> bytesAt(String revision, String file) async {
    final ProcessResult git = await Process.run(
      'git',
      _arguments(['cat-file', 'blob', '$revision:$file']),
      stdoutEncoding: null,
    );
    return git.exitCode == 0 ? git.stdout as List<int> : null;
  }
}
