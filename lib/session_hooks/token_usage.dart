// The tokens a Claude Code session has used, as its transcripts record them. Each
// call of the model is one entry per part of its reply, all with the same message
// id and usage, so a call is counted once. Subagents write transcripts of their
// own, in a folder beside the session's.
import 'dart:io';

import 'package:path/path.dart' as path;

import 'transcript.dart';

class const ModelCall({
  required final DateTime at,

  /// Input read for the first time.
  required final int newInput,

  /// Context reread from the cache.
  required final int reread,
  required final int written,
});

class const SessionModelCalls(
  /// Those of its subagents included.
  final List<ModelCall> calls,
) {
  static Future<SessionModelCalls> read(String? transcriptPath) async {
    if (transcriptPath == null) return const SessionModelCalls([]);
    final subagents = Directory(
      path.join(
        transcriptPath.replaceFirst(RegExp(r'\.jsonl$'), ''),
        'subagents',
      ),
    );
    final transcripts = [
      transcriptPath,
      if (subagents.existsSync())
        for (final entry in subagents.listSync(recursive: true))
          if (entry is File && entry.path.endsWith('.jsonl')) entry.path,
    ];
    final calls = <Object?, ModelCall>{};
    for (final entries in await Future.wait([
      for (final file in transcripts)
        Transcript(file).entriesContaining('"usage"'),
    ])) {
      for (final entry in entries) {
        final message = entry['message'];
        if (entry['type'] != 'assistant' || message is! Map<String, dynamic>) {
          continue;
        }
        final usage = message['usage'];
        if (usage is! Map<String, dynamic>) continue;
        int counted(String key) => usage[key] as int? ?? 0;
        // The last entry of a call wins: a reply's count grows while it streams.
        calls[message['id']] = ModelCall(
          at: DateTime.parse(entry['timestamp'] as String),
          newInput:
              counted('input_tokens') + counted('cache_creation_input_tokens'),
          reread: counted('cache_read_input_tokens'),
          written: counted('output_tokens'),
        );
      }
    }
    return SessionModelCalls(calls.values.toList());
  }

  /// What the calls made from [since] on used together. Null when there are
  /// none, which says nothing was counted rather than nothing was used.
  Map<String, int>? tokensSince(DateTime? since) {
    final counted = [
      for (final call in calls)
        if (since == null || !call.at.isBefore(since)) call,
    ];
    if (counted.isEmpty) return null;
    int sumOf(int Function(ModelCall call) kind) =>
        counted.fold(0, (sum, call) => sum + kind(call));
    return {
      'newInput': sumOf((call) => call.newInput),
      'reread': sumOf((call) => call.reread),
      'written': sumOf((call) => call.written),
    };
  }
}
