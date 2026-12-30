import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../commit/git_process.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deployed_changes.dart';
import '../deploy/earlier_deploys.dart';
import '../projects/deploy_source_hasher.dart';
import '../projects/workbench_project.dart';
import 'agents_at_work.dart';
import 'open_agent_sessions.dart';

/// What changed in an app's source since the version now installed, and which
/// sessions changed it.
class ChangesSinceInstall({required final AgentsAtWork agentsAtWork}) {
  /// What [job] is about to build, compared with what [earlierDeploys] left on
  /// its platform. Null when nothing is known to be installed.
  ///
  /// [listFile] is told each changed file, by change, for the deploy's log.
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
    final Map<String, List<String>> subjectsBySession =
        await _commitSubjectsBySession(
          filesBySession,
          since: installedSourceReadAt,
        );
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
          commitSubjects: subjectsBySession[sessionId] ?? const [],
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
      listFiles(
        session.whatChangedAndDoubt,
        filesBySession[session.sessionId]!,
      );
    }
    if (othersFiles.isNotEmpty) listFiles('No known session', othersFiles);
    return DeployedChanges(
      sessions: sessions,
      otherFileCount: othersFiles.length,
    );
  }

  /// The subjects of the commits made after [since] that touch the files in
  /// [filesBySession]. Each commit is named once, under the session that changed
  /// most of its files, so that a file two sessions share does not list one
  /// session's change under both. A repo git cannot read adds nothing.
  Future<Map<String, List<String>>> _commitSubjectsBySession(
    Map<String, Set<String>> filesBySession, {
    required DateTime since,
  }) async {
    final filesByRepo = <String, Set<String>>{};
    final repoByFolder = <String, String?>{};
    for (final file in filesBySession.values.expand((files) => files)) {
      final String folder = path.dirname(file);
      if (!repoByFolder.containsKey(folder)) {
        final ProcessResult topLevel = await GitProcess.run([
          'rev-parse',
          '--show-toplevel',
        ], workingDirectory: folder);
        repoByFolder[folder] = topLevel.exitCode == 0
            ? (topLevel.stdout as String).trim()
            : null;
      }
      final String? repo = repoByFolder[folder];
      if (repo != null) filesByRepo.putIfAbsent(repo, () => {}).add(file);
    }

    final subjectsBySession = <String, List<String>>{};
    for (final MapEntry(key: repo, value: files) in filesByRepo.entries) {
      // Each commit is a NUL, its subject, then a line for each file of it.
      final ProcessResult log = await GitProcess.run([
        '-c',
        'core.quotepath=false',
        'log',
        '--reverse',
        '--no-merges',
        '--since=${since.toUtc().toIso8601String()}',
        '--format=%x00%s',
        '--name-only',
        '--',
        ...files,
      ], workingDirectory: repo);
      if (log.exitCode != 0) continue;
      // `--name-only` lists only the files asked about.
      for (final commit in (log.stdout as String).split('\x00').skip(1)) {
        final [subject, ...names] = LineSplitter.split(commit).toList();
        final Set<String> committed = {
          for (final name in names)
            if (name.isNotEmpty) path.join(repo, name),
        };
        String? author;
        var mostFiles = 0;
        for (final MapEntry(key: sessionId, value: changed)
            in filesBySession.entries) {
          final int shared = changed.intersection(committed).length;
          if (shared > mostFiles) {
            author = sessionId;
            mostFiles = shared;
          }
        }
        if (author != null) {
          subjectsBySession.putIfAbsent(author, () => []).add(subject);
        }
      }
    }
    return subjectsBySession;
  }
}
