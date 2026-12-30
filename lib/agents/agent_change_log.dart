import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

/// One tool call that may have changed files: an edit of [editedFile], or a
/// command, for which that is null.
class const AgentToolCall({
  required final DateTime startedAt,
  required final DateTime endedAt,
  required final String? editedFile,
}) {
  /// The hook notes a call shortly after it ended, and its length without the
  /// time around it.
  static const _clockSlack = Duration(seconds: 2);

  factory fromJson(Map<String, dynamic> json) => AgentToolCall(
    startedAt: DateTime.fromMillisecondsSinceEpoch(json['startedAt'] as int),
    endedAt: DateTime.fromMillisecondsSinceEpoch(json['endedAt'] as int),
    editedFile: json['file'] as String?,
  );

  Duration get length => endedAt.difference(startedAt);

  bool wasRunningAt(DateTime moment) =>
      !moment.isBefore(startedAt.subtract(_clockSlack)) &&
      !moment.isAfter(endedAt.add(_clockSlack));
}

/// What agent_work/record_change_hook.mjs noted of each session's tool calls.
class AgentChangeLog({
  /// `~/.claude/agent-work`.
  required final String folder,
}) {
  /// Every session with notes, open or closed.
  Future<List<String>> sessionIds() async {
    final logFolder = Directory(folder);
    if (!await logFolder.exists()) return const [];
    return [
      await for (final entry in logFolder.list())
        if (path.extension(entry.path) == '.jsonl')
          path.basenameWithoutExtension(entry.path),
    ];
  }

  /// Empty for a session that began before the hook was installed.
  Future<List<AgentToolCall>> toolCallsOf(String sessionId) async {
    final file = File(path.join(folder, '$sessionId.jsonl'));
    if (!await file.exists()) return const [];
    return [
      for (final line in LineSplitter.split(await file.readAsString()))
        ?_toolCallIn(line),
    ];
  }

  /// Null for a line the hook is still writing.
  AgentToolCall? _toolCallIn(String line) {
    try {
      return AgentToolCall.fromJson(jsonDecode(line) as Map<String, dynamic>);
    } on FormatException {
      return null;
    }
  }

  /// Removes the logs nothing was added to since [cutoff].
  Future<void> deleteUntouchedSince(DateTime cutoff) async {
    final logFolder = Directory(folder);
    if (!await logFolder.exists()) return;
    await for (final entry in logFolder.list()) {
      if (entry is! File) continue;
      if ((await entry.lastModified()).isBefore(cutoff)) await entry.delete();
    }
  }
}
