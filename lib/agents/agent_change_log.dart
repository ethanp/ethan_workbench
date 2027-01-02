import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;

import '../feedback/session_progress.dart';
import 'agent_note.dart';
import 'agent_progress.dart';

const _log = ELogger('AgentChangeLog');

/// Everything noted of one session, oldest first.
class const AgentNotes({
  required final List<AgentToolCall> toolCalls,
  required final List<AgentEvidence> evidence,

  /// Whether a note of what it changed cannot be read, so that [toolCalls] may
  /// miss some.
  final bool lacksToolCalls = false,

  /// Whether a note of how far it is cannot be read, so that [evidence] may miss
  /// some. Says nothing against [toolCalls].
  final bool lacksEvidence = false,
}) {
  /// What the session has shown so far. A test run counts for its changes until
  /// one that began after it, at [lastChangeBeganAt].
  AgentProgress progress({required DateTime? lastChangeBeganAt}) {
    var plan = const <PlanStep>[];
    DateTime? planBeganAt;
    AgentEvidence? lastStep;
    AgentEvidence? lastTests;
    DateTime? committedAt;
    final lastInstalls = <(String, bool), AgentInstall>{};
    for (final shown in evidence) {
      if (shown.step != null) lastStep = shown;
      if (shown.testRun != null) lastTests = shown;
      if (shown.hasCommitted) committedAt = shown.at;
      for (final install in shown.installs) {
        lastInstalls[(install.projectName, install.onPhone)] = install;
      }
      if (shown.plan case final steps?) {
        final Map<String, DateTime?> doneAt = {
          for (final step in plan) step.title: step.doneAt,
        };
        // One that shares no step with the plan before it is for other work.
        if (!steps.any((step) => doneAt.containsKey(step.title))) {
          planBeganAt = shown.at;
        }
        plan = [
          for (final step in steps)
            PlanStep(
              title: step.title,
              doneAt: step.isDone ? doneAt[step.title] ?? shown.at : null,
            ),
        ];
      }
    }
    final AgentTestRun? testRun = lastTests?.testRun;
    return AgentProgress(
      plan: plan,
      planBeganAt: planBeganAt,
      lastStep: lastStep?.step,
      lastStepAt: lastStep?.at,
      testRun: testRun == null
          ? null
          : ProvenTestRun(
              passed: testRun.passed,
              count: testRun.count,
              at: lastTests!.at,
              isSinceLastChange:
                  lastChangeBeganAt == null ||
                  !lastChangeBeganAt.isAfter(testRun.beganAt),
            ),
      committedAt: committedAt,
      installs: lastInstalls.values.toList(),
    );
  }
}

/// What the change hook (change_record_hook.dart) noted of each session's tool
/// calls, each an [AgentNote].
class AgentChangeLog({
  /// `~/.claude/agent-work`.
  required final String folder,
}) {
  /// The unreadable notes already warned of, as `path:line`. Logs are read every
  /// few seconds, and by several of these.
  static final Set<String> _warnedOf = {};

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

  /// Empty for a session that began before the hook was installed. A note that
  /// cannot be read, such as one another version wrote, takes no other with it:
  /// the result says what it lacks.
  Future<AgentNotes> notesOf(String sessionId) async {
    final file = File(path.join(folder, '$sessionId.jsonl'));
    final toolCalls = <AgentToolCall>[];
    final evidence = <AgentEvidence>[];
    var lacksToolCalls = false;
    var lacksEvidence = false;
    if (await file.exists()) {
      final String log = await file.readAsString();
      final List<String> lines = const LineSplitter().convert(log);
      for (final (index, line) in lines.indexed) {
        Map<String, dynamic>? json;
        try {
          json = jsonDecode(line) as Map<String, dynamic>;
          switch (AgentNote.fromJson(json)) {
            case final AgentToolCall toolCall:
              toolCalls.add(toolCall);
            case final AgentEvidence shown:
              evidence.add(shown);
          }
        } catch (error) {
          // The hook is still writing it.
          if (index == lines.length - 1 && !log.endsWith('\n')) break;
          // One that is not even JSON may have been of a change.
          if (json == null || AgentNote.isOfToolCall(json)) {
            lacksToolCalls = true;
          } else {
            lacksEvidence = true;
          }
          if (_warnedOf.add('${file.path}:${index + 1}')) {
            _log.warn(
              'Cannot read note ${index + 1} of session $sessionId',
              error,
            );
          }
        }
      }
    }
    return AgentNotes(
      toolCalls: toolCalls,
      evidence: evidence,
      lacksToolCalls: lacksToolCalls,
      lacksEvidence: lacksEvidence,
    );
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
