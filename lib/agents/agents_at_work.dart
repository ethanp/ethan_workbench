import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:path/path.dart' as path;

import '../commit/git_working_tree.dart';
import 'agent_change_log.dart';
import 'agent_work.dart';
import 'change_hook_check.dart';
import 'deploy_requests.dart';
import 'open_agent_sessions.dart';

const _log = ELogger('AgentsAtWork');

/// Which open Claude Code session changed which uncommitted file.
///
/// An edit names its file. A command does not, so a file it wrote is known by
/// its modification time falling within the command. Only the last write to a
/// file leaves such a trace, and a deleted file leaves none.
class AgentsAtWork({
  required final OpenAgentSessions openSessions,
  required final AgentChangeLog changeLog,
  required final ChangeHookCheck changeHookCheck,
  required final DeployRequests deployRequests,
}) {
  factory onThisMac() {
    final String claudeFolder = path.join(
      Platform.environment['HOME'] ?? '',
      '.claude',
    );
    return AgentsAtWork(
      openSessions: OpenAgentSessions(claudeFolder: claudeFolder),
      changeLog: AgentChangeLog(folder: path.join(claudeFolder, 'agent-work')),
      changeHookCheck: ChangeHookCheck(claudeFolder: claudeFolder),
      deployRequests: DeployRequests(file: DeployRequests.fileOnThisMac),
    );
  }

  static const _logsKeptFor = Duration(days: 14);

  /// Every open session, with its uncommitted changes in [gitRoots]. A repo git
  /// cannot read is left out.
  Future<OpenAgents> read(Iterable<String> gitRoots) async => OpenAgents(
    agents: await _agentsChanging(gitRoots),
    recordingProblem: await changeHookCheck.reasonChangesAreNotRecorded(),
  );

  /// The files among [modifiedAt] that each session changed after [since], by
  /// session id, committed or not. Covers closed sessions too. A file in no
  /// session's set was changed by someone else, or before calls were noted.
  Future<Map<String, Set<String>>> sessionsThatChanged(
    Map<String, DateTime> modifiedAt, {
    required DateTime since,
  }) async {
    final callsBySession = <String, List<AgentToolCall>>{
      for (final sessionId in await changeLog.sessionIds())
        sessionId: (await changeLog.notesOf(sessionId)).toolCalls
            .whereL((toolCall) => toolCall.endedAt.isAfter(since)),
    };
    final filesBySession = <String, Set<String>>{};
    for (final MapEntry(key: sessionId, value: toolCalls)
        in callsBySession.entries) {
      for (final toolCall in toolCalls) {
        if (!modifiedAt.containsKey(toolCall.editedFile)) continue;
        filesBySession
            .putIfAbsent(sessionId, () => {})
            .add(toolCall.editedFile!);
      }
    }
    for (final MapEntry(key: file, value: writtenAt) in modifiedAt.entries) {
      final String? writer = _lastWrite(
        file,
        writtenAt: writtenAt,
        callsBySession: callsBySession,
      )?.session;
      if (writer != null) {
        filesBySession.putIfAbsent(writer, () => {}).add(file);
      }
    }
    return filesBySession;
  }

  Future<List<AgentWork>> _agentsChanging(Iterable<String> gitRoots) async {
    await changeLog.deleteUntouchedSince(DateTime.now().subtract(_logsKeptFor));
    final List<OpenAgentSession> sessions = await openSessions.read();
    final notesBySession = <OpenAgentSession, AgentNotes>{
      for (final session in sessions)
        session: await changeLog.notesOf(session.sessionId),
    };
    final Map<OpenAgentSession, List<AgentToolCall>> callsBySession =
        notesBySession.map(
          (session, notes) => MapEntry(session, notes.toolCalls),
        );
    final changedFiles = <OpenAgentSession, Map<String, DateTime>>{
      for (final session in sessions) session: {},
    };
    await Future.wait(
      gitRoots.toSet().map((gitRoot) async {
        try {
          await _addChangesIn(gitRoot, callsBySession, changedFiles);
        } catch (error, stackTrace) {
          _log.warn('Could not read changes in $gitRoot', error, stackTrace);
        }
      }),
    );
    return [
      for (final MapEntry(key: session, value: changeBeganAt)
          in changedFiles.entries)
        AgentWork(
          sessionId: session.sessionId,
          name: session.name,
          state: session.state,
          stateSince: session.stateSince,
          isRecorded: callsBySession[session]!.isNotEmpty,
          changedFiles: changeBeganAt.keys.toList()..sort(),
          readyFiles: await deployRequests.readyFiles(
            session.sessionId,
            changeBeganAt,
          ),
          progress: notesBySession[session]!.progress(
            lastChangeBeganAt: _latest([
              ...changeBeganAt.values,
              // Committed since, or in a file that others changed after it.
              for (final toolCall in callsBySession[session]!)
                if (toolCall.editedFile case final file?
                    when gitRoots.any((root) => path.isWithin(root, file)))
                  toolCall.startedAt,
            ]),
          ),
        ),
    ]..sort((left, right) {
      final int byState = left.state.index.compareTo(right.state.index);
      return byState != 0 ? byState : left.name.compareTo(right.name);
    });
  }

  static DateTime? _latest(List<DateTime> moments) =>
      moments.isEmpty ? null : moments.reduce((a, b) => a.isAfter(b) ? a : b);

  /// Adds to [changedFiles] when each session began its last change of each
  /// file.
  Future<void> _addChangesIn(
    String gitRoot,
    Map<OpenAgentSession, List<AgentToolCall>> callsBySession,
    Map<OpenAgentSession, Map<String, DateTime>> changedFiles,
  ) async {
    final workingTree = GitWorkingTree.at(gitRoot);
    final Set<String> uncommitted = {
      for (final relativePath in await workingTree.uncommittedPaths())
        path.join(gitRoot, relativePath),
    };
    if (uncommitted.isEmpty) return;

    final editsBySession = <OpenAgentSession, List<AgentToolCall>>{
      for (final MapEntry(key: session, value: toolCalls)
          in callsBySession.entries)
        session: toolCalls.whereL(
          (toolCall) => uncommitted.contains(toolCall.editedFile),
        ),
    };
    final Iterable<AgentToolCall> edits = editsBySession.values.expand(
      (sessionEdits) => sessionEdits,
    );
    // An edit that has been committed since is not among the uncommitted ones.
    final Map<String, DateTime> committedAt = edits.isEmpty
        ? const {}
        : await workingTree.lastCommitTimes(
            since: edits
                .map((edit) => edit.startedAt)
                .reduce((a, b) => a.isBefore(b) ? a : b),
          );
    for (final MapEntry(key: session, value: sessionEdits)
        in editsBySession.entries) {
      for (final edit in sessionEdits) {
        final String file = edit.editedFile!;
        final DateTime? committed =
            committedAt[path.relative(file, from: gitRoot)];
        if (committed != null && edit.endedAt.isBefore(committed)) continue;
        _noteChange(changedFiles[session]!, file, edit);
      }
    }

    for (final file in uncommitted) {
      final FileStat stat = await FileStat.stat(file);
      if (stat.type == FileSystemEntityType.notFound) continue;
      final _FileWrite<OpenAgentSession>? lastWrite = _lastWrite(
        file,
        writtenAt: stat.modified,
        callsBySession: callsBySession,
      );
      if (lastWrite == null) continue;
      _noteChange(changedFiles[lastWrite.session]!, file, lastWrite.toolCall);
    }
  }

  /// Keeps the latest: a command may have written a file that was edited since.
  static void _noteChange(
    Map<String, DateTime> changeBeganAt,
    String file,
    AgentToolCall toolCall,
  ) {
    final DateTime? noted = changeBeganAt[file];
    if (noted != null && noted.isAfter(toolCall.startedAt)) return;
    changeBeganAt[file] = toolCall.startedAt;
  }

  /// Sessions run commands at the same time, so several can cover the moment.
  /// An edit of this very file settles it; otherwise the shortest command is
  /// the likeliest, a long one being a build or a test run.
  _FileWrite<Session>? _lastWrite<Session>(
    String file, {
    required DateTime writtenAt,
    required Map<Session, List<AgentToolCall>> callsBySession,
  }) {
    _FileWrite<Session>? lastWrite;
    for (final MapEntry(key: session, value: toolCalls)
        in callsBySession.entries) {
      for (final toolCall in toolCalls) {
        if (!toolCall.wasRunningAt(writtenAt)) continue;
        if (toolCall.editedFile == file) {
          return _FileWrite(session: session, toolCall: toolCall);
        }
        if (toolCall.editedFile != null) continue;
        if (lastWrite != null && toolCall.length >= lastWrite.toolCall.length) {
          continue;
        }
        lastWrite = _FileWrite(session: session, toolCall: toolCall);
      }
    }
    return lastWrite;
  }
}

class const _FileWrite<Session>({
  required final Session session,
  required final AgentToolCall toolCall,
});
