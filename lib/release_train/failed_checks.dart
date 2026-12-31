import 'dart:io';

import 'package:path/path.dart' as path;

import 'check_failure.dart';
import 'train_check.dart';

/// Where a failed run was kept and what to tell a session of it.
class const KeptFailure({
  required final String file,
  required final String report,
  required final List<String> failedFiles,
});

/// What each check the release train saw fail said, kept to be read later: one
/// file per failed run, with its failing tests and then its whole output. A
/// check that passes on rerun leaves its file.
class FailedChecks(String trainFolder) {
  static const _keptFor = Duration(days: 7);

  /// The end of an output longer than this is what is kept.
  static const _keptOutputLength = 5 * 1024 * 1024;

  /// How much of a failure goes into the answer to a session; the file has all
  /// of it.
  static const _toldTests = 5;
  static const _toldLines = 20;
  static const _toldOutputLines = 30;

  final String folder = path.join(trainFolder, 'failed_checks');
  int _keptCount = 0;

  /// [aboard] names the copies on the train. The report ends in the file's path.
  KeptFailure keep(TrainCheck check, FailedRun run, List<String> aboard) {
    Directory(folder).createSync(recursive: true);
    _forgetOld();
    final String at = DateTime.now().toUtc().toIso8601String();
    final String file = path.join(
      folder,
      '${at.replaceAll(':', '-')}-$pid-${_keptCount++}.log',
    );
    final String output = run.output.length > _keptOutputLength
        ? run.output.substring(run.output.length - _keptOutputLength)
        : run.output;
    File(file).writeAsStringSync(
      [
        '${check.label}, failed $at on the train of ${aboard.join(', ')}',
        if (run.failures.isNotEmpty) ...[
          '',
          'Failing tests:',
          CheckFailure.describe(run.failures),
          for (final failure in run.failures)
            if (failure.printed.isNotEmpty) ...[
              '',
              'Printed by ${failure.name}:',
              failure.printed,
            ],
        ],
        '',
        'Whole output:',
        output,
        '',
      ].join('\n'),
    );
    final List<String> lines = run.output.trim().split('\n');
    final String said = run.failures.isNotEmpty
        ? CheckFailure.describe(
            run.failures,
            mostTests: _toldTests,
            mostLines: _toldLines,
          )
        : lines
              .skip(
                lines.length > _toldOutputLines
                    ? lines.length - _toldOutputLines
                    : 0,
              )
              .join('\n');
    return KeptFailure(
      file: file,
      report: '$said\nAll of it: $file'.trim(),
      failedFiles: run.failedFiles,
    );
  }

  void notePassedOnRerun(KeptFailure failure) =>
      _append(failure, 'It then passed on rerun with every item on.');

  void notePassedAlone(KeptFailure failure) =>
      _append(failure, 'The files then passed when run alone.');

  void noteRanAgain(KeptFailure failure) =>
      _append(failure, 'It then ran again.');

  void _append(KeptFailure failure, String line) =>
      File(failure.file).writeAsStringSync('\n$line\n', mode: FileMode.append);

  void _forgetOld() {
    for (final file in Directory(folder).listSync().whereType<File>()) {
      if (DateTime.now().difference(file.lastModifiedSync()) > _keptFor) {
        file.deleteSync();
      }
    }
  }
}
