import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'command_evidence.dart';

/// The Claude Code hook (PostToolUse, PostToolUseFailure) that notes when each
/// session's tool calls ran, which file an edit was to, and what the session has
/// shown of how far it is, so that Workbench can say who changed a file and how
/// the work goes. It never keeps a command, its output or any file's contents.
///
/// Appends lines to `~/.claude/agent-work/<session id>.jsonl`:
///
///     {"startedAt": ms, "endedAt": ms, "file": "/absolute/path"}
///       a call that may have changed files; "file" for edits only
///     {"at": ms, ...}  what a call showed, any of:
///       "step": "Run every test"     the session's own words for a command
///       "tests": {"passed": true, "count": 12, "beganAt": ms}
///       "hasCommitted": true
///       "installs": [{"apps": "books", "onPhone": false}]
///       "plan": [{"title": "Add the shelf", "isDone": true}]  the whole plan
///
/// lib/agents/agent_change_log.dart reads them.
class const ChangeRecordHook({
  /// `~/.claude/agent-work`.
  required final String folder,
}) {
  static const _maxStepLength = 120;
  static const _changingTools = ['Bash', 'Edit', 'Write', 'NotebookEdit'];

  Future<void> note(Map<String, dynamic> event) async {
    final int endedAt = DateTime.now().millisecondsSinceEpoch;
    final int startedAt = endedAt - (event['duration_ms'] as num? ?? 0).round();
    final tool = event['tool_name'] as String;
    final input = event['tool_input'] as Map<String, dynamic>? ?? const {};
    final editedFile =
        (input['file_path'] ?? input['notebook_path']) as String?;
    final Map<String, Object> evidence = _evidenceOf(
      event,
      input,
      beganAt: startedAt,
    );
    final lines = [
      if (_changingTools.contains(tool))
        {
          'startedAt': startedAt,
          'endedAt': endedAt,
          if (editedFile != null)
            'file': path.normalize(
              path.join(event['cwd'] as String, editedFile),
            ),
        },
      if (evidence.isNotEmpty) {'at': endedAt, ...evidence},
    ];
    if (lines.isEmpty) return;
    await Directory(folder).create(recursive: true);
    await File(path.join(folder, '${event['session_id']}.jsonl')).writeAsString(
      lines.map((line) => '${jsonEncode(line)}\n').join(),
      mode: FileMode.append,
    );
  }

  Map<String, Object> _evidenceOf(
    Map<String, dynamic> event,
    Map<String, dynamic> input, {
    required int beganAt,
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
    final List<ShownInstall> installs = installsShownBy(tool, command, output);
    // A subagent's plan is for its own part of the work.
    final List<Map<String, Object?>>? plan =
        hasFailed || event['agent_id'] != null ? null : _planOf(tool, input);
    return {
      if (command != null)
        if (input['description'] case final String description
            when description.isNotEmpty)
          'step': description.length > _maxStepLength
              ? description.substring(0, _maxStepLength)
              : description,
      if (testRun != null)
        'tests': {
          'passed': testRun.hasPassed && !hasFailed,
          'count': ?testRun.count,
          'beganAt': beganAt,
        },
      if (!hasFailed && (command?.hasCommit ?? false)) 'hasCommitted': true,
      if (installs.isNotEmpty)
        'installs': [for (final install in installs) install.toJson()],
      'plan': ?plan,
    };
  }

  /// The plan a tool call shows its reader, or null when it shows none.
  List<Map<String, Object?>>? _planOf(String tool, Map<String, dynamic> input) {
    if (tool == 'mcp__feedback__report_plan') {
      if (input['steps'] case final List<dynamic> steps) {
        return [
          // A step of joint work also names the item it serves.
          for (final (index, step) in steps.indexed)
            {
              'title': step is Map ? step['title'] : step,
              'isDone': index < (input['done'] as num),
            },
        ];
      }
      return null;
    }
    if (tool != 'mcp__hearthbot__update_progress_checklist') return null;
    final steps = [
      for (final match in RegExp(
        r'^\s*([✓✱○])\s*(.+?)\s*$',
        multiLine: true,
      ).allMatches(input['text'] as String? ?? ''))
        {'title': match[2], 'isDone': match[1] == '✓'},
    ];
    return steps.isEmpty ? null : steps;
  }
}
