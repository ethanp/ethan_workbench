import 'dart:io';

import 'package:path/path.dart' as path;

/// Which Workbench source a program was built from: when the newest commit to
/// it was made, so that of two versions it is known which is older. Written
/// into each build by `scripts/source-version`.
class const WorkbenchVersion._(final int committedAtSeconds)
    implements Comparable<WorkbenchVersion> {
  /// What every answer of the daemon and the feedback service carries.
  static const headerName = 'x-workbench-version';

  /// Where a stored report says which version wrote it.
  static const _writtenByKey = 'writtenByVersion';

  /// A build that was not stamped carries pubspec.yaml's build number, 1.
  static const _earliestStamp = 1000000000;

  /// Of this program, set as it starts. Null when its build was not stamped, as
  /// under `flutter run`.
  static WorkbenchVersion? running;

  /// Null for anything but a stamp.
  static WorkbenchVersion? tryParse(String? stamp) {
    final int? seconds = int.tryParse(stamp?.trim() ?? '');
    return seconds == null || seconds < _earliestStamp
        ? null
        : WorkbenchVersion._(seconds);
  }

  /// Of a program built by `dart build cli`, whose build puts a `version` file
  /// in its bundle. Read it as the program starts: a later build takes the
  /// same path.
  static WorkbenchVersion? ofCompiledProgram() {
    final file = File(
      path.join(
        path.dirname(path.dirname(Platform.resolvedExecutable)),
        'version',
      ),
    );
    return file.existsSync() ? tryParse(file.readAsStringSync()) : null;
  }

  /// Headers that state [running]; none when it is not known.
  static Map<String, String> get headers => {
    if (running case final version?) headerName: '$version',
  };

  /// [report], for a program of another version to read later.
  static Map<String, Object?> stamped(Map<String, Object?> report) => {
    ...report,
    if (running case final version?) _writtenByKey: '$version',
  };

  /// Who wrote a [stamped] report.
  static WorkbenchVersion? writerOf(Map<String, dynamic> report) =>
      switch (report[_writtenByKey]) {
        final String stamp => tryParse(stamp),
        _ => null,
      };

  /// For a person, in this device's time.
  String get caption {
    final String committedAt = DateTime.fromMillisecondsSinceEpoch(
      committedAtSeconds * 1000,
    ).toString().substring(0, 16);
    return 'of $committedAt ($committedAtSeconds)';
  }

  @override
  int compareTo(WorkbenchVersion other) =>
      committedAtSeconds.compareTo(other.committedAtSeconds);

  /// The stamp, as [tryParse] reads it.
  @override
  String toString() => '$committedAtSeconds';

  @override
  bool operator ==(Object other) =>
      other is WorkbenchVersion &&
      other.committedAtSeconds == committedAtSeconds;

  @override
  int get hashCode => committedAtSeconds.hashCode;
}
