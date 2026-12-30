#!/usr/bin/env node
// Claude Code hook (PostToolUse, PostToolUseFailure): notes when each session's
// tool calls ran, and which file an edit was to, so that Workbench can say which
// session changed a file. It never keeps a command or any file's contents.
//
// Appends a line to ~/.claude/agent-work/<session id>.jsonl:
//   {"startedAt": ms, "endedAt": ms, "file": "/absolute/path"}   "file" for edits only
//
// lib/agents/agent_change_log.dart reads them.
import { appendFile, mkdir } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { text } from 'node:stream/consumers';

const event = JSON.parse(await text(process.stdin));
const endedAt = Date.now();
const editedFile = event.tool_input?.file_path ?? event.tool_input?.notebook_path;
const toolCall = {
  startedAt: endedAt - (event.duration_ms ?? 0),
  endedAt,
  ...(editedFile && { file: resolve(event.cwd, editedFile) }),
};
const folder = join(homedir(), '.claude', 'agent-work');
await mkdir(folder, { recursive: true });
await appendFile(join(folder, `${event.session_id}.jsonl`), `${JSON.stringify(toolCall)}\n`);
