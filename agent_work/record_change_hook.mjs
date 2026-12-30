#!/usr/bin/env node
// Claude Code hook (PostToolUse, PostToolUseFailure): notes when each session's
// tool calls ran, which file an edit was to, and what the session has shown of
// how far it is, so that Workbench can say who changed a file and how the work
// goes. It never keeps a command, its output or any file's contents.
//
// Appends lines to ~/.claude/agent-work/<session id>.jsonl:
//   {"startedAt": ms, "endedAt": ms, "file": "/absolute/path"}   a call that may have changed files;
//                                                                "file" for edits only
//   {"at": ms, ...}                                              what a call showed, any of:
//     "step": "Run every test"                                   the session's own words for a command
//     "tests": {"passed": true, "count": 12, "beganAt": ms}
//     "hasCommitted": true
//     "installs": [{"apps": "books", "onPhone": false}]
//     "plan": [{"title": "Add the shelf", "isDone": true}]       always the whole plan
//
// lib/agents/agent_change_log.dart reads them.
import { appendFile, mkdir } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { text } from 'node:stream/consumers';
import { commandsIn, hasCommitted, installsShownBy, outputOf, testRunOf } from './command_evidence.mjs';

const maxStepLength = 120;
const changingTools = ['Bash', 'Edit', 'Write', 'NotebookEdit'];

/** The plan a tool call shows its reader, or undefined when it shows none. */
function planOf(tool, input) {
  if (tool === 'mcp__feedback__report_plan') {
    return input.steps?.map((title, index) => ({ title, isDone: index < input.done }));
  }
  if (tool === 'mcp__hearthbot__update_progress_checklist') {
    const steps = [...(input.text ?? '').matchAll(/^\s*([✓✱○])\s*(.+?)\s*$/gm)]
      .map(([, mark, title]) => ({ title, isDone: mark === '✓' }));
    return steps.length > 0 ? steps : undefined;
  }
  return undefined;
}

function evidenceOf({ tool_name: tool, tool_input: input = {}, tool_response: response, error }, { hasFailed, beganAt }) {
  // A subagent's plan is for its own part of the work.
  const plan = hasFailed || event.agent_id ? undefined : planOf(tool, input);
  const commands = tool === 'Bash' ? commandsIn(input.command ?? '') : '';
  const output = outputOf(hasFailed ? error : response);
  const testRun = tool === 'Bash' ? testRunOf(input.command ?? '', output) : undefined;
  const installs = installsShownBy(tool, commands, output);
  return {
    ...(tool === 'Bash' && input.description ? { step: input.description.slice(0, maxStepLength) } : {}),
    ...(testRun ? { tests: { passed: testRun.passed && !hasFailed, count: testRun.count, beganAt } } : {}),
    ...(!hasFailed && hasCommitted(commands) ? { hasCommitted: true } : {}),
    ...(installs.length > 0 ? { installs } : {}),
    ...(plan ? { plan } : {}),
  };
}

const event = JSON.parse(await text(process.stdin));
const endedAt = Date.now();
const startedAt = endedAt - (event.duration_ms ?? 0);
const lines = [];
if (changingTools.includes(event.tool_name)) {
  const editedFile = event.tool_input?.file_path ?? event.tool_input?.notebook_path;
  lines.push({ startedAt, endedAt, ...(editedFile && { file: resolve(event.cwd, editedFile) }) });
}
const evidence = evidenceOf(event, { hasFailed: event.hook_event_name === 'PostToolUseFailure', beganAt: startedAt });
if (Object.keys(evidence).length > 0) lines.push({ at: endedAt, ...evidence });
if (lines.length > 0) {
  const folder = join(homedir(), '.claude', 'agent-work');
  await mkdir(folder, { recursive: true });
  await appendFile(join(folder, `${event.session_id}.jsonl`), lines.map((line) => `${JSON.stringify(line)}\n`).join(''));
}
