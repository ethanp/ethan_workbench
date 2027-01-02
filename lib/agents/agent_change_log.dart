import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;

import '../feedback/session_progress.dart';
import 'agent_progress.dart';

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

/// What one tool call showed of how far its session is. Null for what it did
/// not show.
class const AgentEvidence({
  required final DateTime at,

  /// The session's own words for the command.
  required final String? step,
  required final AgentTestRun? testRun,
  required final bool hasCommitted,
  required final List<AgentInstall> installs,

  /// The whole plan as the session wrote it then.
  required final List<AgentPlanStep>? plan,
}) {
  factory fromJson(Map<String, dynamic> json) {
    final at = DateTime.fromMillisecondsSinceEpoch(json['at'] as int);
    final tests = json['tests'] as Map<String, dynamic>?;
    return AgentEvidence(
      at: at,
      step: json['step'] as String?,
      testRun: tests == null
          ? null
          : AgentTestRun(
              passed: tests['passed'] as bool,
              count: tests['count'] as int?,
              beganAt: DateTime.fromMillisecondsSinceEpoch(
                tests['beganAt'] as int,
              ),
            ),
      hasCommitted: json['hasCommitted'] as bool? ?? false,
      installs: [
        for (final install in json['installs'] as List<dynamic>? ?? const [])
          AgentInstall(
            projectName: (install as Map<String, dynamic>)['apps'] as String,
            onPhone: install['onPhone'] as bool,
            at: at,
          ),
      ],
      plan: (json['plan'] as List<dynamic>?)?.mapL(
        (step) => AgentPlanStep(
          // Logs are kept for two weeks, and until January 2, 2027 the hook
          // noted a step of joint work whole, as `{title, item}`.
          title: switch ((step as Map<String, dynamic>)['title']) {
            {'title': final String title} => title,
            final title => title as String,
          },
          isDone: step['isDone'] as bool,
        ),
      ),
    );
  }
}

class const AgentTestRun({
  required final bool passed,
  required final int? count,
  required final DateTime beganAt,
});

class const AgentPlanStep({
  required final String title,
  required final bool isDone,
});

/// Everything noted of one session, oldest first.
class const AgentNotes({
  required final List<AgentToolCall> toolCalls,
  required final List<AgentEvidence> evidence,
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
/// calls.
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
  Future<AgentNotes> notesOf(String sessionId) async {
    final file = File(path.join(folder, '$sessionId.jsonl'));
    final toolCalls = <AgentToolCall>[];
    final evidence = <AgentEvidence>[];
    if (await file.exists()) {
      for (final line in LineSplitter.split(await file.readAsString())) {
        final Map<String, dynamic>? note = _noteIn(line);
        if (note == null) continue;
        if (note.containsKey('startedAt')) {
          toolCalls.add(AgentToolCall.fromJson(note));
        } else {
          evidence.add(AgentEvidence.fromJson(note));
        }
      }
    }
    return AgentNotes(toolCalls: toolCalls, evidence: evidence);
  }

  /// Null for a line the hook is still writing.
  Map<String, dynamic>? _noteIn(String line) {
    try {
      return jsonDecode(line) as Map<String, dynamic>;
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
