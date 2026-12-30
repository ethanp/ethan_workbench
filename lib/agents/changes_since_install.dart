import 'dart:io';

import 'package:path/path.dart' as path;

import '../deploy/deploy_job.dart';
import '../deploy/deployed_changes.dart';
import '../deploy/earlier_deploys.dart';
import '../projects/deploy_source_hasher.dart';
import '../projects/workbench_project.dart';
import 'agents_at_work.dart';
import 'open_agent_sessions.dart';

/// Which sessions changed an app's source since the version now installed.
class ChangesSinceInstall({required final AgentsAtWork agentsAtWork}) {
  /// What [job] is about to build, compared with what [earlierDeploys] left on
  /// its platform. Null when nothing is known to be installed.
  ///
  /// [listFile] is told each changed file, by session, for the deploy's log.
  Future<DeployedChanges?> read(
    DeployJob job, {
    required WorkbenchProject project,
    required EarlierDeploys earlierDeploys,
    required void Function(String line) listFile,
  }) async {
    // Installing an earlier build puts in what that build held.
    if (job.asDeploy.installStep.existingBuild) {
      return earlierDeploys.lastBuild?.changes;
    }
    final DateTime? installedSourceReadAt =
        earlierDeploys.installedSourceReadAt;
    if (installedSourceReadAt == null) return null;

    final changedFiles = <String, DateTime>{};
    for (final file in await DeploySourceHasher.sourceFiles(
      projectPath: project.path,
      platform: job.platform,
    )) {
      final FileStat stat = await FileStat.stat(file);
      if (stat.type == FileSystemEntityType.notFound) continue;
      if (stat.modified.isAfter(installedSourceReadAt)) {
        changedFiles[file] = stat.modified;
      }
    }
    if (changedFiles.isEmpty) {
      return const DeployedChanges(sessions: [], otherFileCount: 0);
    }

    final Map<String, Set<String>> filesBySession = await agentsAtWork
        .sessionsThatChanged(changedFiles, since: installedSourceReadAt);
    final openSessions = <String, OpenAgentSession>{
      for (final session in await agentsAtWork.openSessions.read())
        session.sessionId: session,
    };
    final sessions = <SessionChanges>[
      for (final MapEntry(key: sessionId, value: files)
          in filesBySession.entries)
        SessionChanges(
          sessionId: sessionId,
          title: openSessions[sessionId]?.name,
          fileCount: files.length,
          wasUnfinished:
              sessionId != job.requestingSessionId &&
              (openSessions[sessionId]?.state.isUnfinished ?? false),
        ),
    ]..sort((left, right) => right.fileCount.compareTo(left.fileCount));
    final Set<String> othersFiles = changedFiles.keys.toSet().difference(
      filesBySession.values.expand((files) => files).toSet(),
    );

    listFile('Changed since the installed version:');
    void listFiles(String who, Iterable<String> files) {
      listFile('  $who');
      for (final file in files.toList()..sort()) {
        listFile('    ${path.relative(file, from: project.path)}');
      }
    }

    for (final session in sessions) {
      listFiles(session.nameAndDoubt, filesBySession[session.sessionId]!);
    }
    if (othersFiles.isNotEmpty) listFiles('No known session', othersFiles);
    return DeployedChanges(
      sessions: sessions,
      otherFileCount: othersFiles.length,
    );
  }
}
