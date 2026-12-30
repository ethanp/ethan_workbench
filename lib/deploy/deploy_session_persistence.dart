import 'dart:convert';

import 'package:ethan_utils/ethan_utils.dart';

import 'dart:io';

import 'package:path/path.dart' as path;

import '../cursor/workbench_cursor_dirs.dart';
import 'deploy_job.dart';

/// On-disk snapshot of the active deploy, by which a restarted daemon reclaims
/// it.
class const DeploySessionRecord({
  required final DeployJob activeJob,
  required final String projectPath,
  required final String exitCodePath,
  final String? logPath,
  final int? pid,
}) {
  Map<String, Object?> toJson() => {
    'activeJob': activeJob.toJson(),
    'projectPath': projectPath,
    'exitCodePath': exitCodePath,
    if (logPath != null) 'logPath': logPath,
    if (pid != null) 'pid': pid,
  };

  factory fromJson(Map<String, dynamic> json) {
    return DeploySessionRecord(
      activeJob: DeployJob.fromJson(json['activeJob'] as Map<String, dynamic>),
      projectPath: json['projectPath'] as String,
      exitCodePath: json['exitCodePath'] as String,
      logPath: json['logPath'] as String?,
      pid: json['pid'] as int?,
    );
  }
}

const _log = ELogger('DeploySessionPersistence');

class DeploySessionPersistence({final int worker = 0}) {
  DeploySessionPersistence forWorker(int worker) =>
      worker == 0 ? this : DeploySessionPersistence(worker: worker);
  Future<Directory> _supportDirectory() =>
      WorkbenchCursorDirs.supportOrWorkbench();

  Future<File> _sessionFile() async {
    final supportDirectory = await _supportDirectory();
    final name = worker == 0
        ? 'active_deploy_session.json'
        : 'active_deploy_session_$worker.json';
    return File(path.join(supportDirectory.path, name));
  }

  Future<String> exitCodePathFor(String jobId) async {
    final supportDirectory = await _supportDirectory();
    return path.join(supportDirectory.path, 'deploy_exit_$jobId.txt');
  }

  Future<String> logPathFor(String jobId) async {
    final supportDirectory = await _supportDirectory();
    return path.join(supportDirectory.path, 'deploy_log_$jobId.txt');
  }

  Future<DeploySessionRecord?> read() async {
    final file = await _sessionFile();
    if (!await file.exists()) return null;
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, dynamic>) return null;
      return DeploySessionRecord.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  Future<File> _waitQueueFile() async {
    final supportDirectory = await _supportDirectory();
    return File(path.join(supportDirectory.path, 'waiting_deploys.json'));
  }

  /// The deploys waiting to begin, kept apart from the active one: held
  /// deploys wait while nothing is active.
  Future<List<DeployJob>> readWaitQueue() async {
    final file = await _waitQueueFile();
    if (!await file.exists()) return const [];
    try {
      return (jsonDecode(await file.readAsString()) as List<dynamic>).mapL(
        (job) => DeployJob.fromJson(job as Map<String, dynamic>),
      );
    } catch (error, stackTrace) {
      _log.warn('Could not read the waiting deploys', error, stackTrace);
      return const [];
    }
  }

  Future<void> writeWaitQueue(List<DeployJob> waiting) async {
    final file = await _waitQueueFile();
    await _writeAtomically(
      file,
      jsonEncode(waiting.mapL((job) => job.toJson())),
    );
  }

  Future<void> write(DeploySessionRecord record) async {
    final file = await _sessionFile();
    await _writeAtomically(file, jsonEncode(record.toJson()));
  }

  Future<void> _writeAtomically(File file, String contents) async {
    await file.parent.create(recursive: true);
    final temporary = await file.parent.createTemp('.deploy-checkpoint-');
    try {
      final pending = File(path.join(temporary.path, 'checkpoint.json'));
      await pending.writeAsString(contents, flush: true);
      await pending.rename(file.path);
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  Future<void> clear({String? exitCodePath, String? logPath}) async {
    final file = await _sessionFile();
    if (await file.exists()) {
      await file.delete();
    }
    if (exitCodePath != null && exitCodePath.isNotEmpty) {
      final exitFile = File(exitCodePath);
      if (await exitFile.exists()) {
        await exitFile.delete();
      }
    }
    if (logPath != null && logPath.isNotEmpty) {
      final logFile = File(logPath);
      if (await logFile.exists()) {
        await logFile.delete();
      }
    }
  }
}
