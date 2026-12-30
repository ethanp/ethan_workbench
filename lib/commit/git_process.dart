import 'dart:convert';
import 'dart:io';

import 'package:pool/pool.dart';

/// Runs git for Workbench, at most [maxAtOnce] at a time in one isolate. Further
/// calls wait their turn.
///
/// Each running git holds several of the server's open files, and macOS gives a
/// launchd agent 256. Reading every repo and feedback copy at once used them
/// all, and then nothing else in the server could open a file or a socket.
abstract final class GitProcess {
  static const maxAtOnce = 16;

  static final Pool _turns = Pool(maxAtOnce);

  /// Like [Process.run]. With [input], it is written to git's stdin.
  ///
  /// A git that itself waits for another [GitProcess] call can deadlock.
  static Future<ProcessResult> run(
    List<String> args, {
    required String workingDirectory,
    Map<String, String>? environment,
    String? input,
    Encoding? stdoutEncoding = systemEncoding,
    Encoding? stderrEncoding = systemEncoding,
  }) {
    return _turns.withResource(() async {
      if (input == null) {
        return Process.run(
          'git',
          args,
          workingDirectory: workingDirectory,
          environment: environment,
          stdoutEncoding: stdoutEncoding,
          stderrEncoding: stderrEncoding,
        );
      }
      final Process process = await Process.start(
        'git',
        args,
        workingDirectory: workingDirectory,
        environment: environment,
      );
      final Future<String> stdout = process.stdout
          .transform(utf8.decoder)
          .join();
      final Future<String> stderr = process.stderr
          .transform(utf8.decoder)
          .join();
      process.stdin.write(input);
      await process.stdin.close();
      return ProcessResult(
        process.pid,
        await process.exitCode,
        await stdout,
        await stderr,
      );
    });
  }
}
