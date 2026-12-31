import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;

import 'check_failure.dart';
import 'failed_checks.dart';
import 'json_lines.dart';
import 'mac_load.dart';
import 'train_check.dart';

/// One flaky test, test file or check, to be listed in the flaky tests item.
class const FlakyTest({
  /// What it is listed by: one already in an open item is not added again.
  required final String heading,
  required final String app,
  required final String details,
}) {
  factory fromJson(Map<String, dynamic> json) => FlakyTest(
    heading: json['heading'] as String,
    app: json['app'] as String,
    details: json['details'] as String,
  );

  Map<String, String> toJson() => {
    'heading': heading,
    'app': app,
    'details': details,
  };
}

/// Tests the release train saw both fail and pass on the same committed code,
/// and the feedback that gets them fixed: the service adds them all to the one
/// flaky tests item that no session has started, or files it.
///
/// `code` below names a check's kind, its package and the committed trees it
/// reads, so that equal values mean the same test of the same code.
class FlakyTests(
  String folder, {
  required final Future<void> Function(List<FlakyTest> tests) fileFlakyTests,
  required final void Function(String line) log,
}) {
  /// What the flaky tests item opens with.
  static const itemOpening =
      'Flaky tests the release train found\n\n'
      'Each of these failed and still passed on the same committed code. Find '
      'the causes and remove them. Do not add retries, skips or longer '
      'timeouts.\n\n'
      'A bundling flake failed inside a test bundle and passed alone: remove '
      'the state that leaks between files (mock handlers, singletons, caches) '
      'and take the file off ~/.claude/test-unbundled.json, so that it is '
      'bundled again (agent-rules/rules/fast-tests.md). Keeping it unbundled '
      'is only a workaround.';

  /// How long a failure is kept for a later pass on the same code to show it
  /// flaky.
  static const _failureCountsFor = Duration(hours: 24);

  /// Of one failure, what goes into the item; the kept file has all of it.
  static const _listedFailureLength = 5000;

  late final JsonLines _failures = JsonLines(
    path.join(_folder, 'failed_tests.jsonl'),
  );
  late final JsonLines _unfiled = JsonLines(
    path.join(_folder, 'flaky_tests_to_file.jsonl'),
  );
  final String _folder = folder;

  bool _stillCounts(Map<String, dynamic> failure) =>
      DateTime.now().millisecondsSinceEpoch - (failure['at'] as int) <
      _failureCountsFor.inMilliseconds;

  String _appOf(TrainCheck check) =>
      RegExp(r'^Flutter/([^/]+)').firstMatch(check.folder)?.group(1) ??
      'workbench';

  String _testHeading(TrainCheck check, String? file, String name) =>
      'Flaky test: ${file == null ? check.folder : path.join(check.folder, file)}: $name';

  String _ranOn(String label, {int? load}) =>
      '($label, load ${load ?? oneMinuteLoad().round()} on '
      '${Platform.numberOfProcessors} cores)';

  /// [failures] as the item lists them, ending in where all of it is kept.
  String _listed(List<CheckFailure> failures, KeptFailure kept) {
    final String said = failures.isEmpty
        ? kept.report
        : [
            CheckFailure.describe(failures),
            for (final failure in failures)
              if (failure.printed.isNotEmpty)
                'Printed by ${failure.name}:\n${failure.printed}',
          ].join('\n');
    return '${said.substring(0, min(said.length, _listedFailureLength))}\n'
        'All of it: ${kept.file}';
  }

  /// [kept] is the run that had the [failures]; when it names none, what it
  /// reported stands for them.
  void noteFailure(
    String code, {
    required String label,
    required List<CheckFailure> failures,
    required KeptFailure kept,
  }) {
    Directory(_folder).createSync(recursive: true);
    Map<String, Object?> noted(CheckFailure? failure) => {
      'name': ?failure?.name,
      'file': ?failure?.file,
      'said': _listed([?failure], kept),
      'code': code,
      'label': label,
      'at': DateTime.now().millisecondsSinceEpoch,
      'load': oneMinuteLoad().round(),
    };
    _failures.append([
      if (failures.isEmpty) noted(null),
      for (final failure in failures) noted(failure),
    ]);
  }

  /// A pass of the files of [check], or of the whole of it. Whatever of it had
  /// failed on this code is queued for [fileWaiting].
  void notePass(String code, TrainCheck check) {
    final Map<String, String> flaky = {};
    for (final failure in _failures.read()) {
      if (failure['code'] != code || !_stillCounts(failure)) continue;
      // A failure in no known file is only answered by the whole check.
      if (check.files != null && !check.files!.contains(failure['file'])) {
        continue;
      }
      final String? name = failure['name'] as String?;
      flaky[name == null
              ? 'Flaky check: ${failure['label']}'
              : _testHeading(check, failure['file'] as String?, name)] =
          'Failed, then passed on the same committed code '
          '${_ranOn(failure['label'] as String, load: failure['load'] as int)}.\n'
          '${failure['said']}';
    }
    _queue(check, flaky);
  }

  /// What of one run of [check] failed and then passed alone, [kept] being the
  /// failing run.
  void notePassedAlone(
    TrainCheck check,
    FailedBeforeRerun passedAlone, {
    required KeptFailure kept,
  }) {
    final Set<String> files = {
      ...passedAlone.bundledFiles,
      ...passedAlone.otherFiles,
    };
    // A bundle that failed as a whole names none of its files.
    final List<CheckFailure> unattributed = [
      for (final failure in passedAlone.failures)
        if (!files.contains(failure.file)) failure,
    ];
    List<CheckFailure> failuresIn(String file) {
      final List<CheckFailure> inFile = [
        for (final failure in passedAlone.failures)
          if (failure.file == file) failure,
      ];
      return inFile.isEmpty ? unattributed : inFile;
    }

    final String ranOn = _ranOn(check.label);
    _queue(check, {
      for (final file in passedAlone.bundledFiles)
        'Bundling flake: ${path.join(check.folder, file)}':
            'Failed inside a test bundle, then passed alone $ranOn.\n'
            '${_listed(failuresIn(file), kept)}',
      for (final file in passedAlone.otherFiles)
        for (final failure in failuresIn(file))
          _testHeading(check, file, failure.name):
              'Failed, then passed on the same committed code $ranOn.\n'
              '${_listed([failure], kept)}',
      if (passedAlone.isCrashPassedOnRerun)
        'Flaky check: ${check.label}':
            'Crashed in no known file, then passed on rerun $ranOn.\n'
            '${_listed(passedAlone.failures, kept)}',
    });
  }

  /// [detailsByHeading] of [check], to be filed.
  void _queue(TrainCheck check, Map<String, String> detailsByHeading) {
    if (detailsByHeading.isEmpty) return;
    log(detailsByHeading.keys.join('\n'));
    Directory(_folder).createSync(recursive: true);
    _unfiled.append([
      for (final MapEntry(key: heading, value: details)
          in detailsByHeading.entries)
        FlakyTest(
          heading: heading,
          app: _appOf(check),
          details: details,
        ).toJson(),
    ]);
  }

  /// Files all that is queued at once. What the service does not take stays for
  /// the next train.
  Future<void> fileWaiting() async {
    final List<FlakyTest> waiting = [
      for (final record in _unfiled.read()) FlakyTest.fromJson(record),
    ];
    if (waiting.isEmpty) return;
    try {
      await fileFlakyTests(waiting);
    } on Exception catch (error) {
      log(
        'Could not file the flaky tests, so the next train tries again: $error',
      );
      return;
    }
    _unfiled.write(const []);
    _failures.write(_failures.read().where(_stillCounts).toList());
  }
}
