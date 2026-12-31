import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'train_check.dart';

/// A whole suite to run because the train landed changes after running only
/// part of it.
class const OwedFullSuite({
  required final TrainCheck check,

  /// The copies whose changes landed since the suite last ran whole.
  required final List<String> riders,
  required final String landedAt,

  /// What the whole suite failed with, kept until it is filed as feedback.
  final String? unfiledFailure,
}) {
  factory fromJson(Map<String, dynamic> json) => OwedFullSuite(
    check: TrainCheck(
      kind: TrainCheckKind.test,
      folder: json['folder'] as String,
      label: json['label'] as String,
      needs: (json['needs'] as List<dynamic>).cast<String>(),
    ),
    riders: (json['riders'] as List<dynamic>).cast<String>(),
    landedAt: json['landedAt'] as String,
    unfiledFailure: json['unfiledFailure'] as String?,
  );

  Map<String, Object> toJson() => {
    'folder': check.folder,
    'label': check.label,
    'needs': check.needs!,
    'riders': riders,
    'landedAt': landedAt,
    'unfiledFailure': ?unfiledFailure,
  };

  String get failureHeading => 'Full suite fails after landing: ${check.label}';

  /// The app the feedback about it is for.
  String get app =>
      RegExp(r'^Flutter/([^/]+)').firstMatch(check.folder)?.group(1) ??
      'workbench';

  OwedFullSuite failedWith(String report) => OwedFullSuite(
    check: check,
    riders: riders,
    landedAt: landedAt,
    unfiledFailure:
        '$failureHeading\n\n'
        'The release train ran only the tests that import what changed, and '
        'landed it. The whole suite then failed on main, so main or an '
        'installed app may be broken. Landed since it last ran whole: '
        '${riders.join(', ')}.\n'
        'If the train should have run these tests before landing, fix how it '
        'picks them too (lib/release_train/affected_tests.dart in Workbench).'
        '\n\n$report',
  );
}

/// The suites still to be run whole, kept in the release train's folder.
class const OwedFullSuites(final String trainFolder) {
  File get _file => File(path.join(trainFolder, 'owed_full_suites.json'));

  List<OwedFullSuite> read() => _file.existsSync()
      ? [
          for (final owed
              in jsonDecode(_file.readAsStringSync()) as List<dynamic>)
            OwedFullSuite.fromJson(owed as Map<String, dynamic>),
        ]
      : [];

  void _write(Iterable<OwedFullSuite> owed) => _file
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(jsonEncode([for (final each in owed) each.toJson()]));

  /// Notes what a landing of [riders] leaves owed. [partlyRun] are the whole
  /// suites it ran only part of; [wholeRun] the folders whose suite it ran
  /// whole, which owe nothing now.
  void noteLanding({
    required List<TrainCheck> partlyRun,
    required Set<String> wholeRun,
    required List<String> riders,
  }) {
    final Map<String, OwedFullSuite> owedByFolder = {
      for (final owed in read()) owed.check.folder: owed,
    }..removeWhere((folder, _) => wholeRun.contains(folder));
    for (final check in partlyRun) {
      owedByFolder[check.folder] = OwedFullSuite(
        check: check,
        riders: {...?owedByFolder[check.folder]?.riders, ...riders}.toList(),
        landedAt: DateTime.now().toUtc().toIso8601String(),
      );
    }
    _write(owedByFolder.values);
  }

  /// Keeps what [failed] failed with, unless more has landed since it ran.
  void keep(OwedFullSuite failed) => _write([
    for (final owed in read()) _isSameRun(owed, failed) ? failed : owed,
  ]);

  /// Drops [settled], unless more has landed since it ran.
  void settle(OwedFullSuite settled) => _write([
    for (final owed in read())
      if (!_isSameRun(owed, settled)) owed,
  ]);

  bool _isSameRun(OwedFullSuite owed, OwedFullSuite other) =>
      owed.check.folder == other.check.folder &&
      owed.landedAt == other.landedAt;
}
