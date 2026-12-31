import 'package:path/path.dart' as path;

import '../agents/agent_change_log.dart';
import '../agents/noted_tool_calls.dart';
import '../agents/agent_work.dart';
import '../agents/open_agent_sessions.dart';
import '../release_train/feedback_copies.dart';
import '../release_train/git_checkout.dart';
import '../release_train/train_queue.dart';
import 'held_checkout.dart';

/// Reads which checkouts hold the release train back, from its queue and what
/// is uncommitted now.
class const HeldCheckoutReader(
  final FeedbackCopies copies, {
  required final OpenAgentSessions openSessions,
  required final AgentChangeLog changeLog,
}) {
  Future<List<HeldCheckout>> read() async {
    final Map<String, Set<String>> blockingByRepo = {};
    final Map<String, Set<String>> pendingByRepo = {};
    final Map<String, Set<String>> waitingByRepo = {};
    final Map<String, String> queuedSinceByRepo = {};
    for (final rider in TrainQueue(copies.root).riders()) {
      for (final MapEntry(key: repo, value: commits) in rider.heads.entries) {
        final git = GitCheckout(path.join(copies.codeRoot, repo));
        final Set<String> pending = pendingByRepo[repo] ??= {
          ...await git.pendingFiles(),
        };
        if (pending.isEmpty) continue;
        final Set<String> inTheWay = pending.intersection({
          ...await git.paths([
            'diff',
            '--name-only',
            '-z',
            commits.base,
            commits.head,
          ]),
        });
        if (inTheWay.isEmpty) continue;
        blockingByRepo.putIfAbsent(repo, () => {}).addAll(inTheWay);
        // ISO 8601 times of one zone sort as text.
        queuedSinceByRepo.update(
          repo,
          (earlier) =>
              earlier.compareTo(rider.queuedAt) < 0 ? earlier : rider.queuedAt,
          ifAbsent: () => rider.queuedAt,
        );
        final List<String> sharers = copies.sharersOf(rider.name);
        waitingByRepo
            .putIfAbsent(repo, () => {})
            .addAll(sharers.isEmpty ? [rider.name] : sharers);
      }
    }
    if (blockingByRepo.isEmpty) return const [];

    final NotedToolCalls<String> notes = await NotedToolCalls.read(changeLog);
    final Map<String, OpenAgentSession> sessions = {
      for (final session in await openSessions.read())
        session.sessionId: session,
    };
    return [
      for (final repo in blockingByRepo.keys.toList()..sort())
        HeldCheckout(
          repo: repo,
          files: await _filesOf(
            repo,
            blocking: blockingByRepo[repo]!,
            pending: pendingByRepo[repo]!,
            notes: notes,
            sessions: sessions,
          ),
          waitingItemCount: waitingByRepo[repo]!.length,
          waitingSince: DateTime.parse(queuedSinceByRepo[repo]!),
        ),
    ];
  }

  /// The blocking files, and whatever else their known writers left pending, so
  /// that handing over does not split a change.
  Future<List<HeldFile>> _filesOf(
    String repo, {
    required Set<String> blocking,
    required Set<String> pending,
    required NotedToolCalls<String> notes,
    required Map<String, OpenAgentSession> sessions,
  }) async {
    final Map<String, FileWriters> writersByFile = {
      for (final file in pending)
        file: await notes.writersOf(path.join(copies.codeRoot, repo, file)),
    };
    final Set<String> blockingWriters = {
      for (final file in blocking) ?writersByFile[file]!.certainWriter,
    };
    return [
      for (final file in pending.toList()..sort())
        if (blocking.contains(file) ||
            blockingWriters.contains(writersByFile[file]!.certainWriter))
          HeldFile(
            file: file,
            writer: switch (writersByFile[file]!.certainWriter) {
              final String sessionId =>
                sessions[sessionId]?.name ??
                    'closed session ${sessionId.split('-').first}',
              null => null,
            },
            isBeingWritten: writersByFile[file]!.everyWriter.any(
              (sessionId) => switch (sessions[sessionId]?.state) {
                AgentState.working || AgentState.waitingForAnswer => true,
                _ => false,
              },
            ),
            blocksTrain: blocking.contains(file),
          ),
    ];
  }
}
