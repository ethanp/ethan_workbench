import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;

import 'agent_work.dart';

const _log = ELogger('OpenAgentSessions');

/// A Claude Code session whose process is running.
class const OpenAgentSession({
  required final String sessionId,
  required final String name,
  required final AgentState state,
  required final DateTime? stateSince,
}) {
  String? get feedbackIdStart => AgentWork.feedbackIdStartIn(name);
}

/// The Claude Code sessions open on this Mac, as Claude Code itself lists them
/// in `sessions/<pid>.json`. A session that waits on an answer has a file in
/// `open-questions/`, kept by the question hook (question_hook.dart), which is
/// empty until the question was dealt with.
class OpenAgentSessions({
  /// `~/.claude`.
  required final String claudeFolder,
  final Future<Set<int>> Function(Set<int> processIds) _whichAreRunning =
      _runningAmong,
}) {
  Future<List<OpenAgentSession>> read() async {
    final sessionsByProcessId = <int, Map<String, dynamic>>{};
    for (final file in _filesIn('sessions')) {
      if (path.extension(file.path) != '.json') continue;
      try {
        final session =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        sessionsByProcessId[session['pid'] as int] = session;
      } catch (error, stackTrace) {
        // Claude Code may be writing or removing it right now.
        _log.warn('Could not read ${file.path}', error, stackTrace);
      }
    }
    if (sessionsByProcessId.isEmpty) return const [];
    final Set<int> running = await _whichAreRunning(
      sessionsByProcessId.keys.toSet(),
    );
    final Set<String> askingSessionIds = {
      for (final file in _filesIn('open-questions'))
        if (file.statSync().size == 0)
          path.basename(file.path).split('.').first,
    };
    return [
      for (final MapEntry(key: processId, value: session)
          in sessionsByProcessId.entries)
        if (running.contains(processId))
          OpenAgentSession(
            sessionId: session['sessionId'] as String,
            name: session['name'] as String? ?? 'Claude',
            state: askingSessionIds.contains(session['sessionId'])
                ? AgentState.waitingForAnswer
                // Only `idle` means its turn is over.
                : session['status'] == 'idle'
                ? AgentState.finished
                : AgentState.working,
            stateSince: switch (session['statusUpdatedAt']) {
              final int moment => DateTime.fromMillisecondsSinceEpoch(moment),
              _ => null,
            },
          ),
    ];
  }

  List<File> _filesIn(String folderName) {
    final folder = Directory(path.join(claudeFolder, folderName));
    if (!folder.existsSync()) return const [];
    return folder.listSync().whereType<File>().toList();
  }

  static Future<Set<int>> _runningAmong(Set<int> processIds) async {
    // Exits 1 when some are gone, and still lists the others.
    final ProcessResult listing = await Process.run('/bin/ps', [
      '-o',
      'pid=',
      '-p',
      processIds.join(','),
    ]);
    return LineSplitter.split(listing.stdout as String)
        .map((line) => int.tryParse(line.trim()))
        .nonNulls
        .toSet();
  }
}
