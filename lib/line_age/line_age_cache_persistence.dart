import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'line_age_analyzer.dart';
import 'line_age_report.dart';
import 'project_source_git_state.dart';

class const LineAgeCacheRecord({
  required final String gitRoot,
  required final MeasuredLineAge measured,
}) {
  Map<String, Object?> toJson() => {
    'gitRoot': gitRoot,
    'gitState': measured.gitState.toJson(),
    'countingFingerprint': measured.countingFingerprint,
    'report': measured.report.toJson(),
  };

  factory fromJson(Map<String, dynamic> json) {
    return LineAgeCacheRecord(
      gitRoot: json['gitRoot'] as String,
      measured: MeasuredLineAge(
        gitState: ProjectSourceGitState.fromJson(json['gitState']),
        // Missing before `line_age.yaml` existed; empty forces a recount.
        countingFingerprint: json['countingFingerprint'] as String? ?? '',
        report: LineAgeReport.fromJson(json['report'] as Map<String, dynamic>),
      ),
    );
  }
}

/// Disk store for line-age reports under application support.
const _log = ELogger('LineAgeCachePersistence');

class LineAgeCachePersistence({final Directory? _directoryOverride}) {
  Future<Directory> _directory() async {
    final override = _directoryOverride;
    if (override != null) return override;
    final supportDirectory = await getApplicationSupportDirectory();
    return Directory(path.join(supportDirectory.path, 'line_age_cache'));
  }

  Future<File> _fileFor(String gitRoot) async {
    final directory = await _directory();
    final digest = sha256.convert(utf8.encode(path.normalize(gitRoot)));
    return File(path.join(directory.path, '$digest.json'));
  }

  Future<Map<String, LineAgeCacheRecord>> readAll() async {
    final directory = await _directory();
    if (!await directory.exists()) return {};
    final records = <String, LineAgeCacheRecord>{};
    await for (final entity in directory.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final json = jsonDecode(await entity.readAsString());
        if (json is! Map<String, dynamic>) continue;
        final record = LineAgeCacheRecord.fromJson(json);
        records[path.normalize(record.gitRoot)] = record;
      } catch (error, stackTrace) {
        // One unreadable cache file must not hide the others; the project is
        // re-analyzed on the next run.
        _log.warn(
          'Skipping unreadable Line age cache ${entity.path}',
          error,
          stackTrace,
        );
      }
    }
    return records;
  }

  /// The Mac app's own folder. The service shares it, so neither measures
  /// again what the other already has.
  static Directory get ofThisMac => Directory(
    path.join(
      Platform.environment['HOME']!,
      'Library/Application Support/com.ethan.workbench/line_age_cache',
    ),
  );

  /// Best effort: a report that cannot be stored is measured again next time.
  Future<void> write({
    required String gitRoot,
    required MeasuredLineAge measured,
  }) async {
    final normalizedRoot = path.normalize(gitRoot);
    try {
      final file = await _fileFor(normalizedRoot);
      await file.parent.create(recursive: true);
      // Renamed into place: the Mac app and the service both read and write
      // here, and must never see half a report.
      final unfinished = File('${file.path}.$pid.tmp');
      await unfinished.writeAsString(
        jsonEncode(
          LineAgeCacheRecord(
            gitRoot: normalizedRoot,
            measured: measured,
          ).toJson(),
        ),
      );
      await unfinished.rename(file.path);
    } catch (error, stackTrace) {
      _log.warn(
        'Could not store the Line age of $normalizedRoot',
        error,
        stackTrace,
      );
    }
  }
}
