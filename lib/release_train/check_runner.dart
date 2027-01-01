import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'affected_checks.dart';
import 'check_failure.dart';
import 'mac_load.dart';
import 'train_check.dart';

/// A check that could not be run, which says nothing about the code and so may
/// not count as a failure.
class const CheckNotRun(final String message) implements Exception {
  @override
  String toString() => message;
}

/// Runs checks on this Mac with `flutter`, the timing script and `node`.
class CheckRunner(
  /// `Active/`, whose test runner and node reporter are used.
  final String codeRoot,
) {
  static const _flutter = '/opt/homebrew/bin/flutter';
  static const _node = '/opt/homebrew/bin/node';
  static const _dart = '/opt/homebrew/share/flutter/bin/dart';
  static const _mostCheckTime = Duration(minutes: 30);

  /// `scripts/timed_test` exits with this when it refuses to start.
  static const _refusedToStart = 75;

  /// Checks of different packages share dependencies, so one generates at a
  /// time.
  Future<void> _generating = Future.value();

  /// Resolves the dependencies of the package in [folder], writing its lock
  /// file. False when pub could not.
  Future<bool> resolveDependencies(String folder) async {
    final (int exitCode, String output) = await _printedBy(
      _flutter,
      ['pub', 'get'],
      folder,
      const {},
    );
    if (exitCode != 0) stdout.writeln(output);
    return exitCode == 0;
  }

  /// Runs `dart format` on [files], by their paths under [folder], printing
  /// what it said when it could not format one.
  Future<void> formatDartFiles(String folder, List<String> files) async {
    final (int exitCode, String output) = await _printedBy(
      _dart,
      ['format', ...files],
      folder,
      const {},
    );
    if (exitCode != 0) stdout.writeln(output);
  }

  /// Runs [check] on the code in [folder]. Null when it passes. A run of tests
  /// appends how far along each file is to [progressFile], when given one. What
  /// a whole suite failed with before running files again goes to
  /// [onFailedBeforeRerun], whether or not the run passes.
  Future<FailedRun?> run(
    TrainCheck check,
    String folder, {
    String? progressFile,
    void Function(FailedBeforeRerun earlier)? onFailedBeforeRerun,
  }) async {
    final String workingFolder = path.join(folder, check.folder);
    // Main may not have the package or its tests yet.
    if (!Directory(workingFolder).existsSync()) return null;
    // A whole suite is left to the runner, which bundles it.
    final List<String> tests =
        check.files != null || check.kind != TrainCheckKind.test
        ? AffectedChecks.testFilesOf(check, workingFolder)
        : const [];
    if (tests.isEmpty &&
        (check.files != null || check.kind == TrainCheckKind.smoke)) {
      return null;
    }
    stdout.writeln('Checking: ${check.label}');
    final Directory reportFolder = Directory.systemTemp.createTempSync(
      'train_check_',
    );
    final String reportFile = path.join(
      reportFolder.path,
      'test_failures.json',
    );
    final beforeRerunFile = File(
      path.join(reportFolder.path, 'failed_before_rerun.json'),
    );
    try {
      final String? generationFailure = await _generate(
        folder,
        check.needs ?? const [],
      );
      if (generationFailure != null) {
        return FailedRun(output: generationFailure);
      }
      final bool isFlutterTest =
          check.kind == TrainCheckKind.test ||
          check.kind == TrainCheckKind.smoke;
      final (String executable, List<String> arguments) = _commandOf(
        check.kind,
        tests,
        progressFile,
      );
      final bool isOverloadedBefore = MacLoad.now().isOverloaded;
      final (int exitCode, String output) = await _printedBy(
        executable,
        arguments,
        workingFolder,
        {
          if (isFlutterTest) ...{
            'RELEASE_TRAIN_TEST_RUN': '1',
            'TEST_FAILURES_FILE': reportFile,
            'TEST_PROGRESS_FILE': ?progressFile,
            'TEST_FAILED_BEFORE_RERUN_FILE': beforeRerunFile.path,
          },
        },
      );
      if (beforeRerunFile.existsSync()) {
        onFailedBeforeRerun?.call(
          FailedBeforeRerun.fromJson(
            jsonDecode(beforeRerunFile.readAsStringSync())
                as Map<String, dynamic>,
          ),
        );
      }
      if (exitCode == 0) return null;
      if (exitCode == _refusedToStart) {
        throw CheckNotRun('${check.label} did not start: $output');
      }
      final List<CheckFailure> failures = check.kind == TrainCheckKind.node
          ? CheckFailure.fromNodeOutput(output)
          : _reportedIn(reportFile);
      return FailedRun(
        failedFiles:
            check.kind == TrainCheckKind.test ||
                check.kind == TrainCheckKind.node
            ? failedTestFiles(failures, workingFolder)
            : const [],
        failures: failures,
        output: output,
        isOnOverloadedMac: isOverloadedBefore || MacLoad.now().isOverloaded,
      );
    } finally {
      reportFolder.deleteSync(recursive: true);
    }
  }

  /// The test files the failures name, from [folder].
  static List<String> failedTestFiles(
    List<CheckFailure> failures,
    String folder,
  ) {
    if (!failures.every((failure) => failure.namesTestFile)) return [];
    return [
      for (final file in {for (final failure in failures) failure.file!})
        if (File(path.join(folder, file)).existsSync()) file,
    ];
  }

  List<CheckFailure> _reportedIn(String reportFile) {
    final file = File(reportFile);
    if (!file.existsSync()) return [];
    return [
      for (final failure
          in jsonDecode(file.readAsStringSync()) as List<dynamic>)
        CheckFailure.fromJson(failure as Map<String, dynamic>),
    ];
  }

  (String, List<String>) _commandOf(
    TrainCheckKind kind,
    List<String> tests,
    String? progressFile,
  ) {
    final String testRunner = path.join(
      codeRoot,
      'Flutter/workbench/scripts/timed_test',
    );
    return switch (kind) {
      TrainCheckKind.analyze => (_flutter, ['analyze', '--no-fatal-infos']),
      TrainCheckKind.test => (testRunner, tests),
      // Not timed: one test's time would read as its whole file's in Slow
      // checks.
      TrainCheckKind.smoke => (
        testRunner,
        ['--untimed', ...tests, '--tags', 'smoke'],
      ),
      TrainCheckKind.node => (
        _node,
        [
          '--test',
          '--test-timeout=60000',
          // Node appends what the reporter says to the file, beside its own
          // report.
          if (progressFile != null) ...[
            '--test-reporter=spec',
            '--test-reporter-destination=stdout',
            '--test-reporter=${path.join(codeRoot, 'Flutter/workbench/agent_work/node_progress_reporter.mjs')}',
            '--test-reporter-destination=$progressFile',
          ],
          ...tests,
        ],
      ),
      // In the mode a deploy builds, so that it fails here if it would fail
      // there.
      TrainCheckKind.buildMacos => (_flutter, ['build', 'macos', '--profile']),
      TrainCheckKind.buildIos => (
        _flutter,
        ['build', 'ios', '--release', '--no-codesign', '--no-tree-shake-icons'],
      ),
    };
  }

  /// Its exit code and all it printed. Ends one that takes too long.
  Future<(int, String)> _printedBy(
    String executable,
    List<String> arguments,
    String workingFolder,
    Map<String, String> environment,
  ) async {
    final Process process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingFolder,
      environment: environment,
    );
    final output = StringBuffer();
    final Future<void> streams = Future.wait([
      for (final stream in [process.stdout, process.stderr])
        stream
            .transform(const Utf8Decoder(allowMalformed: true))
            .forEach(output.write),
    ]);
    var isTimedOut = false;
    final timeLimit = Timer(_mostCheckTime, () {
      isTimedOut = true;
      process.kill();
    });
    final int exitCode = await process.exitCode;
    timeLimit.cancel();
    await streams;
    if (isTimedOut) {
      output.write('\nStopped after ${_mostCheckTime.inMinutes} minutes.');
    }
    return (exitCode, output.toString());
  }

  /// Generated Dart is not committed, so it is built from whatever is stacked.
  /// Resolves to what a build that failed printed, else null.
  Future<String?> _generate(String folder, List<String> packages) {
    final Future<String?> generated = _generating.then((_) async {
      for (final package in packages) {
        final String workingFolder = path.join(folder, package);
        final pubspec = File(path.join(workingFolder, 'pubspec.yaml'));
        if (!pubspec.existsSync() ||
            !RegExp(
              r'^\s+build_runner:',
              multiLine: true,
            ).hasMatch(pubspec.readAsStringSync())) {
          continue;
        }
        final (int exitCode, String output) = await _printedBy(
          _flutter,
          [
            'pub',
            'run',
            'build_runner',
            'build',
            '--delete-conflicting-outputs',
          ],
          workingFolder,
          const {},
        );
        if (exitCode != 0) {
          return 'build_runner failed in $package:\n$output';
        }
      }
      return null;
    });
    _generating = generated.then((_) {}, onError: (Object _) {});
    return generated;
  }
}
