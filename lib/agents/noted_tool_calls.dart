import 'dart:io';

import 'package:path/path.dart' as path;

import '../release_train/git_checkout.dart';
import 'agent_change_log.dart';
import 'agent_note.dart';

/// The call that was running when a file was last written.
class const FileWrite<Session>({
  required final Session session,
  required final AgentToolCall toolCall,
});

/// Who the notes show writing one file that has uncommitted changes.
class const FileWriters({
  /// Sessions that edited it since it was last committed.
  required final Set<String> editors,

  /// Whose call was running at its latest write, or null when none was, or the
  /// file is deleted.
  final String? lastWriter,

  /// Whether that call was an edit of this file, not a command that may only
  /// have been running at the time.
  final bool wasLastWriteAnEdit = false,

  /// Sessions with a note of a change that cannot be read, so that any of them
  /// may have written it too.
  final Set<String> possibleWriters = const {},
}) {
  /// The one session known to have written what is pending, or null when that
  /// cannot be said for certain.
  String? get certainWriter =>
      wasLastWriteAnEdit &&
          {
            ...editors,
            ...possibleWriters,
          }.every((writer) => writer == lastWriter)
      ? lastWriter
      : null;

  Set<String> get everyWriter => {...editors, ?lastWriter};
}

/// The tool calls each session was noted making, read for who wrote a file.
/// A command that rewrites a file leaves no note of which file, so only the
/// latest write of one can be traced to it.
///
/// Imports nothing of Flutter: the CLI reads it, compiled without Flutter.
class const NotedToolCalls<Session>(
  final Map<Session, List<AgentToolCall>> callsBySession, {

  /// The sessions of which a tool call is missing, its note being unreadable.
  final Set<Session> lackingCalls = const {},
}) {
  static Future<NotedToolCalls<String>> read(AgentChangeLog changeLog) async {
    final notesBySession = <String, AgentNotes>{
      for (final sessionId in await changeLog.sessionIds())
        sessionId: await changeLog.notesOf(sessionId),
    };
    return NotedToolCalls(
      notesBySession.map(
        (sessionId, notes) => MapEntry(sessionId, notes.toolCalls),
      ),
      lackingCalls: {
        for (final MapEntry(key: sessionId, value: notes)
            in notesBySession.entries)
          if (notes.lacksToolCalls) sessionId,
      },
    );
  }

  /// Sessions run commands at the same time, so several can cover the moment.
  /// An edit of this very file settles it; otherwise the shortest command is
  /// the likeliest, a long one being a build or a test run.
  FileWrite<Session>? lastWriteOf(String file, {required DateTime writtenAt}) {
    FileWrite<Session>? lastWrite;
    for (final MapEntry(key: session, value: toolCalls)
        in callsBySession.entries) {
      for (final toolCall in toolCalls) {
        if (!toolCall.wasRunningAt(writtenAt)) continue;
        if (toolCall.editedFile == file) {
          return FileWrite(session: session, toolCall: toolCall);
        }
        if (toolCall.editedFile != null) continue;
        if (lastWrite != null && toolCall.length >= lastWrite.toolCall.length) {
          continue;
        }
        lastWrite = FileWrite(session: session, toolCall: toolCall);
      }
    }
    return lastWrite;
  }
}

extension FileWritersOfNotes on NotedToolCalls<String> {
  /// [file] is absolute and in a git checkout.
  Future<FileWriters> writersOf(String file) async {
    var folder = path.dirname(file);
    // A deleted file may have taken its folder with it.
    while (!await Directory(folder).exists()) {
      folder = path.dirname(folder);
    }
    // What was edited before the file was last committed is in that commit.
    final String committedSeconds = await GitCheckout(folder)
        .run(['log', '-1', '--format=%ct', '--', file]);
    final DateTime? committedAt = committedSeconds.isEmpty
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            int.parse(committedSeconds) * 1000,
          );
    final Set<String> editors = {
      for (final MapEntry(key: sessionId, value: toolCalls)
          in callsBySession.entries)
        if (toolCalls.any(
          (toolCall) =>
              toolCall.editedFile == file &&
              (committedAt == null || toolCall.endedAt.isAfter(committedAt)),
        ))
          sessionId,
    };
    final FileStat stat = await FileStat.stat(file);
    if (stat.type == FileSystemEntityType.notFound) {
      return FileWriters(editors: editors, possibleWriters: lackingCalls);
    }
    final FileWrite<String>? lastWrite = lastWriteOf(
      file,
      writtenAt: stat.modified,
    );
    return FileWriters(
      editors: editors,
      lastWriter: lastWrite?.session,
      wasLastWriteAnEdit: lastWrite?.toolCall.editedFile == file,
      possibleWriters: lackingCalls,
    );
  }
}
