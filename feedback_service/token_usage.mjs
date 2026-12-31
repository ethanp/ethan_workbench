// The tokens a Claude Code session has used, as its transcripts record them. Each
// call of the model is one entry per part of its reply, all with the same message
// id and usage, so a call is counted once. Subagents write transcripts of their
// own, in a folder beside the session's.
import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';

async function linesOf(transcript) {
  return (await readFile(transcript, 'utf8').catch(() => '')).split('\n');
}

/** The session's calls of the model, those of its subagents included. */
export async function modelCallsOf(transcriptPath) {
  const subagentFolder = join(transcriptPath.replace(/\.jsonl$/, ''), 'subagents');
  const subagentTranscripts = (await readdir(subagentFolder, { recursive: true }).catch(() => []))
    .filter((name) => name.endsWith('.jsonl'))
    .map((name) => join(subagentFolder, name));
  const calls = new Map();
  for (const line of (await Promise.all([transcriptPath, ...subagentTranscripts].map(linesOf))).flat()) {
    if (!line.includes('"usage"')) continue;
    let entry;
    try {
      entry = JSON.parse(line);
    } catch {
      continue; // The last line may still be being written.
    }
    const usage = entry.type === 'assistant' && entry.message?.usage;
    if (!usage) continue;
    // The last entry of a call wins: a reply's count grows while it streams.
    calls.set(entry.message.id, {
      at: Date.parse(entry.timestamp),
      newInput: (usage.input_tokens ?? 0) + (usage.cache_creation_input_tokens ?? 0),
      reread: usage.cache_read_input_tokens ?? 0,
      written: usage.output_tokens ?? 0,
    });
  }
  return [...calls.values()];
}

/**
 * When the session itself, not a subagent of it, last had a reply from the model, in
 * milliseconds; undefined when it never did. Claude Code writes some replies itself,
 * such as after an error, which use nothing.
 */
export async function lastModelRequestAt(transcriptPath) {
  for (const line of (await linesOf(transcriptPath)).reverse()) {
    if (!line.includes('"usage"')) continue;
    let entry;
    try {
      entry = JSON.parse(line);
    } catch {
      continue; // The last line may still be being written.
    }
    if (entry.type === 'assistant' && entry.message?.usage?.output_tokens > 0) return Date.parse(entry.timestamp);
  }
  return undefined;
}

/**
 * What the calls made from `since` on used together: input read for the first
 * time, context reread from the cache, and what was written. Undefined when
 * there are none, which says nothing was counted rather than nothing was used.
 */
export function tokensOf(calls, since = 0) {
  const counted = calls.filter((call) => call.at >= since);
  if (counted.length === 0) return undefined;
  const sumOf = (kind) => counted.reduce((sum, call) => sum + call[kind], 0);
  return { newInput: sumOf('newInput'), reread: sumOf('reread'), written: sumOf('written') };
}
