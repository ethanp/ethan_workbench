import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;

import 'check_failure.dart';
import 'json_lines.dart';
import 'mac_load.dart';
import 'train_check.dart';

/// Feedback that gets one flaky test fixed.
class const FlakyReport({
  required final String heading,
  required final String app,
  required final String message,
}) {
  factory fromJson(Map<String, dynamic> json) => FlakyReport(
    heading: json['heading'] as String,
    app: json['app'] as String,
    message: json['message'] as String,
  );

  Map<String, String> toJson() => {
    'heading': heading,
    'app': app,
    'message': message,
  };
}

/// Tests the release train saw both fail and pass on the same committed code,
/// and the feedback that gets each one fixed: one open item per test, which gets
/// a session of its own.
///
/// `code` below names a check's kind, its package and the committed trees it
/// reads, so that equal values mean the same test of the same code.
class FlakyTests(
  String folder, {

  /// Files it unless one so headed is open.
  required final Future<void> Function(FlakyReport report) fileFeedback,
  required final void Function(String line) log,
}) {
  /// How long a failure is kept for a later pass on the same code to show it
  /// flaky.
  static const _failureCountsFor = Duration(hours: 24);

  /// Leaves room for the rest of the message within what the service takes.
  static const _keptFailureLength = 8000;

  late final JsonLines _failures = JsonLines(
    path.join(_folder, 'failed_tests.jsonl'),
  );
  late final JsonLines _unfiled = JsonLines(
    path.join(_folder, 'unfiled_flaky_tests.jsonl'),
  );
  final String _folder = folder;

  bool _stillCounts(Map<String, dynamic> failure) =>
      DateTime.now().millisecondsSinceEpoch - (failure['at'] as int) <
      _failureCountsFor.inMilliseconds;

  /// [report] is what the run said, which stands for its [failures] when it
  /// names none.
  void noteFailure(
    String code, {
    required String label,
    required List<CheckFailure> failures,
    required String report,
  }) {
    Directory(_folder).createSync(recursive: true);
    Map<String, Object?> noted(String? name, String? file, String said) => {
      'name': ?name,
      'file': ?file,
      'said': said.substring(0, min(said.length, _keptFailureLength)),
      'code': code,
      'label': label,
      'at': DateTime.now().millisecondsSinceEpoch,
      'load': oneMinuteLoad().round(),
    };
    _failures.append([
      if (failures.isEmpty) noted(null, null, report),
      for (final failure in failures)
        noted(failure.name, failure.file, CheckFailure.describe([failure])),
    ]);
  }

  /// A pass of the files of [check], or of the whole of it. Whatever of it had
  /// failed on this code is queued for [fileWaiting].
  void notePass(String code, TrainCheck check) {
    final Map<String, Map<String, dynamic>> flaky = {};
    for (final failure in _failures.read()) {
      if (failure['code'] != code || !_stillCounts(failure)) continue;
      // A failure in no known file is only answered by the whole check.
      if (check.files != null && !check.files!.contains(failure['file'])) {
        continue;
      }
      final String? name = failure['name'] as String?;
      final String? file = failure['file'] as String?;
      flaky[name == null
              ? 'Flaky check: ${failure['label']}'
              : 'Flaky test: ${file == null ? check.folder : path.join(check.folder, file)}: $name'] =
          failure;
    }
    if (flaky.isEmpty) return;
    final String app =
        RegExp(r'^Flutter/([^/]+)').firstMatch(check.folder)?.group(1) ??
        'workbench';
    log(flaky.keys.join('\n'));
    _unfiled.append([
      for (final MapEntry(key: heading, value: failure) in flaky.entries)
        FlakyReport(
          heading: heading,
          app: app,
          message:
              '$heading\n\n'
              'The release train saw it fail and then pass on the same committed code (${failure['label']}, '
              'load ${failure['load']} on ${Platform.numberOfProcessors} cores). Find the cause and remove it. '
              'Do not add retries, skips or longer timeouts.\n\n'
              'The failure:\n${failure['said']}',
        ).toJson(),
    ]);
  }

  /// Files what is queued. What the service does not take stays for the next
  /// train.
  Future<void> fileWaiting() async {
    final List<FlakyReport> waiting = [
      for (final record in _unfiled.read()) FlakyReport.fromJson(record),
    ];
    if (waiting.isEmpty) return;
    final List<FlakyReport> unfiled = [];
    for (final report in waiting) {
      try {
        await fileFeedback(report);
      } on Exception catch (error) {
        log(
          'Could not file "${report.heading}", so the next train tries again: $error',
        );
        unfiled.add(report);
      }
    }
    _unfiled.write([for (final report in unfiled) report.toJson()]);
    _failures.write(_failures.read().where(_stillCounts).toList());
  }
}
