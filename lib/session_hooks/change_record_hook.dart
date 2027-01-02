import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../agents/agent_note.dart';
import '../agents/agent_progress.dart';
import 'command_evidence.dart';

/// The Claude Code hook (PostToolUse, PostToolUseFailure) that notes when each
/// session's tool calls ran, which file an edit was to, and what the session has
/// shown of how far it is, so that Workbench can say who changed a file and how
/// the work goes. It never keeps a command, its output or any file's contents.
///
/// Appends each [AgentNote] as a line to
/// `~/.claude/agent-work/<session id>.jsonl`, which
/// lib/agents/agent_change_log.dart reads.
class const ChangeRecordHook({
  /// `~/.claude/agent-work`.
  required final String folder,
}) {
  static const _maxStepLength = 120;
  static const _changingTools = ['Bash', 'Edit', 'Write', 'NotebookEdit'];

  Future<void> note(Map<String, dynamic> event) async {
    final List<AgentNote> notes = _notesOf(event);
    if (notes.isEmpty) return;
    await Directory(folder).create(recursive: true);
    await File(path.join(folder, '${event['session_id']}.jsonl')).writeAsString(
      notes.map((note) => '${jsonEncode(note.toJson())}\n').join(),
      mode: FileMode.append,
    );
  }

  List<AgentNote> _notesOf(Map<String, dynamic> event) {
    final endedAt = DateTime.now();
    final DateTime startedAt = endedAt.subtract(
      Duration(milliseconds: (event['duration_ms'] as num? ?? 0).round()),
    );
    final input = event['tool_input'] as Map<String, dynamic>? ?? const {};
    final editedFile =
        (input['file_path'] ?? input['notebook_path']) as String?;
    final AgentEvidence evidence = _evidenceOf(
      event,
      input,
      beganAt: startedAt,
      endedAt: endedAt,
    );
    return [
      if (_changingTools.contains(event['tool_name']))
        AgentToolCall(
          startedAt: startedAt,
          endedAt: endedAt,
          editedFile: editedFile == null
              ? null
              : path.normalize(path.join(event['cwd'] as String, editedFile)),
        ),
      if (!evidence.showsNothing) evidence,
    ];
  }

  AgentEvidence _evidenceOf(
    Map<String, dynamic> event,
    Map<String, dynamic> input, {
    required DateTime beganAt,
    required DateTime endedAt,
  }) {
    final tool = event['tool_name'] as String;
    final bool hasFailed = event['hook_event_name'] == 'PostToolUseFailure';
    final ShellCommand? command = tool == 'Bash'
        ? ShellCommand(input['command'] as String? ?? '')
        : null;
    final String output = toolOutputText(
      event[hasFailed ? 'error' : 'tool_response'],
    );
    final ShownTestRun? testRun = command?.testRunShownBy(output);
    return AgentEvidence(
      at: endedAt,
      step: switch (input['description']) {
        final String description
            when command != null && description.isNotEmpty =>
          description.length > _maxStepLength
              ? description.substring(0, _maxStepLength)
              : description,
        _ => null,
      },
      testRun: testRun == null
          ? null
          : AgentTestRun(
              passed: testRun.hasPassed && !hasFailed,
              count: testRun.count,
              beganAt: beganAt,
            ),
      hasCommitted: !hasFailed && (command?.hasCommit ?? false),
      installs: [
        for (final install in installsShownBy(tool, command, output))
          AgentInstall(
            projectName: install.apps,
            onPhone: install.onPhone,
            at: endedAt,
          ),
      ],
      // A subagent's plan is for its own part of the work.
      plan: hasFailed || event['agent_id'] != null
          ? null
          : _checklistShownBy(tool, input),
    );
  }

  /// The checklist a project thread shows its reader, which is kept nowhere
  /// else; null when the call shows none. The plan a session reports on
  /// feedback is the feedback service's to keep, so it is not noted here.
  List<AgentPlanStep>? _checklistShownBy(
    String tool,
    Map<String, dynamic> input,
  ) {
    if (tool != 'mcp__hearthbot__update_progress_checklist') return null;
    final steps = [
      for (final match in RegExp(
        r'^\s*([✓✱○])\s*(.+?)\s*$',
        multiLine: true,
      ).allMatches(input['text'] as String? ?? ''))
        AgentPlanStep(title: match[2]!, isDone: match[1] == '✓'),
    ];
    return steps.isEmpty ? null : steps;
  }
}
