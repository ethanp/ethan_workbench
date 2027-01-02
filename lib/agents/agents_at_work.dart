import 'dart:io';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;

import '../commit/git_working_tree.dart';
import 'agent_change_log.dart';
import 'agent_note.dart';
import 'agent_progress.dart';
import 'agent_work.dart';
import 'change_hook_check.dart';
import 'deploy_requests.dart';
import 'noted_tool_calls.dart';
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
  /// cannot read is left out. [withDiffs] also reads each one's
  /// [AgentWork.repoDiffs], copies of the code included, which takes seconds
  /// with several copies; only what shows them asks. A session on feedback has no
  /// plan here: `FeedbackSessionPlans` adds it.
  Future<OpenAgents> read(
    Iterable<String> gitRoots, {
    bool withDiffs = false,
  }) async {
    await changeLog.deleteUntouchedSince(DateTime.now().subtract(_logsKeptFor));
    final notesBySession = <OpenAgentSession, AgentNotes>{
      for (final session in await openSessions.read())
        session: await changeLog.notesOf(session.sessionId),
    };
    return OpenAgents(
      agents: await _agentsChanging(
        gitRoots,
        notesBySession,
        withDiffs: withDiffs,
      ),
      recordingProblem: await changeHookCheck.reasonChangesAreNotRecorded(),
      incompleteNotes: [
        for (final MapEntry(key: session, value: notes)
            in notesBySession.entries)
          if (notes.lacksToolCalls || notes.lacksEvidence)
            IncompleteNotes(
              sessionId: session.sessionId,
              sessionName: session.name,
              state: session.state,
              lacksChanges: notes.lacksToolCalls,
              lacksProgress: notes.lacksEvidence,
            ),
      ],
    );
  }

  /// The files among [modifiedAt] that each session changed after [since], by
  /// session id, committed or not. Covers closed sessions too. A file in no
  /// session's set was changed by someone else, before calls were noted, or by a
  /// call whose note cannot be read.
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
      final String? writer = NotedToolCalls(callsBySession)
          .lastWriteOf(file, writtenAt: writtenAt)
          ?.session;
      if (writer != null) {
        filesBySession.putIfAbsent(writer, () => {}).add(file);
      }
    }
    return filesBySession;
  }

  Future<List<AgentWork>> _agentsChanging(
    Iterable<String> gitRoots,
    Map<OpenAgentSession, AgentNotes> notesBySession, {
    required bool withDiffs,
  }) async {
    final Map<OpenAgentSession, List<AgentToolCall>> callsBySession =
        notesBySession.map(
          (session, notes) => MapEntry(session, notes.toolCalls),
        );
    final changedFiles = <OpenAgentSession, Map<String, DateTime>>{
      for (final session in notesBySession.keys) session: {},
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
    final Map<OpenAgentSession, List<SessionRepoDiff>> repoDiffs = withDiffs
        ? await _repoDiffs(gitRoots.toSet(), changedFiles)
        : const {};
    return [
      for (final MapEntry(key: session, value: changeBeganAt)
          in changedFiles.entries)
        AgentWork(
          repoDiffs: repoDiffs[session] ?? const [],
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
          progress: _progressOf(
            session,
            notesBySession[session]!,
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

  /// A session on feedback is shown without a plan from its notes: hooks before
  /// January 2, 2027 noted one there, which was seldom up to date.
  static AgentProgress _progressOf(
    OpenAgentSession session,
    AgentNotes notes, {
    required DateTime? lastChangeBeganAt,
  }) {
    final AgentProgress progress = notes.progress(
      lastChangeBeganAt: lastChangeBeganAt,
    );
    return session.feedbackIdStart == null
        ? progress
        : progress.planned(const [], beganAt: null);
  }

  /// Each session's changes: in its own copy of the code when it has one, and
  /// in the checkouts under Active/. A repo git cannot read is left out.
  Future<Map<OpenAgentSession, List<SessionRepoDiff>>> _repoDiffs(
    Set<String> gitRoots,
    Map<OpenAgentSession, Map<String, DateTime>> changedFiles,
  ) async {
    final checkoutChanges = <String, Future<List<SessionFileChange>>>{};
    // Rounds of the same feedback share a copy, read once.
    final copyDiffs = <String, Future<SessionRepoDiff?>>{};
    final diffsBySession = <OpenAgentSession, List<SessionRepoDiff>>{};
    for (final MapEntry(key: session, value: changeBeganAt)
        in changedFiles.entries) {
      final List<Future<SessionRepoDiff?>> reads = [
        for (final gitRoot in gitRoots) ...[
          if (_copyOf(gitRoot, session) case final copy?)
            copyDiffs.putIfAbsent(copy, () => _copyDiff(gitRoot, copy)),
          if (changeBeganAt.keys.any(
            (file) => _isInRepo(file, gitRoot, gitRoots),
          ))
            _checkoutDiff(
              gitRoot,
              changeBeganAt.keys.toSet(),
              checkoutChanges.putIfAbsent(
                gitRoot,
                () => GitWorkingTree.at(gitRoot).fileChangesSince('HEAD'),
              ),
            ),
        ],
      ];
      diffsBySession[session] = (await Future.wait(reads)).nonNulls.toList()
        ..sort((left, right) => left.gitRoot.compareTo(right.gitRoot));
    }
    return diffsBySession;
  }

  /// Whether [gitRoot] is the innermost repo holding [file].
  static bool _isInRepo(String file, String gitRoot, Set<String> gitRoots) =>
      path.isWithin(gitRoot, file) &&
      !gitRoots.any(
        (inner) => path.isWithin(gitRoot, inner) && path.isWithin(inner, file),
      );

  /// The copy of [gitRoot] that a session started on feedback works in (see
  /// lib/release_train/feedback_copies.dart). `.feedback_copies/` sits in
  /// Active/, one or two folders above a repo.
  static String? _copyOf(String gitRoot, OpenAgentSession session) {
    final String? feedbackIdStart = session.feedbackIdStart;
    if (feedbackIdStart == null) return null;
    for (final codeRoot in [
      path.dirname(gitRoot),
      path.dirname(path.dirname(gitRoot)),
    ]) {
      final String copy = path.join(
        codeRoot,
        '.feedback_copies',
        feedbackIdStart,
        path.relative(gitRoot, from: codeRoot),
      );
      if (Directory(copy).existsSync()) return copy;
    }
    return null;
  }

  Future<SessionRepoDiff?> _copyDiff(String gitRoot, String copy) async {
    try {
      final workingTree = GitWorkingTree.at(copy);
      // What main has gained since is not the session's.
      final String base = await workingTree.headCommit(
        sharedWith: await GitWorkingTree.at(gitRoot).headCommit(),
      );
      final List<SessionFileChange> files = await workingTree.fileChangesSince(
        base,
      );
      if (files.isEmpty) return null;
      return SessionRepoDiff(
        gitRoot: gitRoot,
        checkout: copy,
        base: base,
        files: files,
      );
    } catch (error, stackTrace) {
      _log.warn('Could not read changes in $copy', error, stackTrace);
      return null;
    }
  }

  Future<SessionRepoDiff?> _checkoutDiff(
    String gitRoot,
    Set<String> sessionFiles,
    Future<List<SessionFileChange>> allChanges,
  ) async {
    try {
      final List<SessionFileChange> files = [
        for (final change in await allChanges)
          if (sessionFiles.contains(path.join(gitRoot, change.path))) change,
      ];
      if (files.isEmpty) return null;
      return SessionRepoDiff(
        gitRoot: gitRoot,
        checkout: gitRoot,
        base: 'HEAD',
        files: files,
      );
    } catch (error, stackTrace) {
      _log.warn('Could not read changes in $gitRoot', error, stackTrace);
      return null;
    }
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
      final FileWrite<OpenAgentSession>? lastWrite = NotedToolCalls(
        callsBySession,
      ).lastWriteOf(file, writtenAt: stat.modified);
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
}
