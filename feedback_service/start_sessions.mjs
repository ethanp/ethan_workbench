#!/usr/bin/env node
// Starts a Claude Code session for the oldest feedback nobody has begun, or for
// design-first feedback whose review the user has answered. One pass over all
// that can start now; see the README for when to run it and for its settings.
import { execFile } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { feedbackClient, requireEnv } from './feedback_client.mjs';

const run = promisify(execFile);

/** A session that works has reported its first tool call by then. */
const beginsWithinMs = 2 * 60 * 1000;

/** Its own report of how it ended has arrived by then, if one is coming. */
const reportsEndWithinMs = 2 * 60 * 1000;

/** Its copy stays this long after it resolved its feedback, while it winds up. */
const windsUpWithinMs = 10 * 60 * 1000;

export const stuckStep = 'Stuck before it began. It waits for you on the Mac';

const sessionNameOf = (feedback) => `Feedback ${feedback.id.slice(0, 8)}`;

/**
 * Tells the service what a session cannot say itself: that it ended before it
 * did anything, waits at a prompt only the user can answer, or was cut off.
 */
async function reportSilentSession(feedback, { request, claudeSessionWith, now }) {
  const { id, status, claudeSession, sessionStartedAt, progress } = feedback;
  if (status !== 'working' || !claudeSession) return;
  const hasBegun = progress && progress.step !== stuckStep;
  const quietSince = Date.parse(hasBegun ? progress.updatedAt : sessionStartedAt);
  if (now - quietSince < (hasBegun ? reportsEndWithinMs : beginsWithinMs)) return;
  const session = await claudeSessionWith(claudeSession);
  const isOver = !session || ['done', 'failed', 'stopped'].includes(session.state);
  if (isOver && !hasBegun) {
    await request('POST', `/feedback/${id}/never-began`);
  } else if (isOver) {
    await request('POST', `/feedback/${id}/progress`, { step: 'Its session ended without finishing', hasStopped: true });
  } else if (session.state === 'blocked' && !progress) {
    await request('POST', `/feedback/${id}/progress`, {
      step: stuckStep,
      note: `Claude Code asks something before this session can begin. Run this in a terminal on the Mac and answer it: claude attach ${session.id}`,
    });
  }
}

/**
 * Resolves to the id it started a session for, or null when there was nothing to
 * start. `startSession(feedback)` resolves to `{ claudeSession, isIsolated }`, the
 * session's id for Claude Code and whether it works in a copy of its own; it must
 * reject if no session began, and the item then waits for the next pass.
 * `claudeSessionWith(id)` resolves to that session's `{ id, state }`, or undefined.
 */
export async function startNextSession({ request, startSession, claudeSessionWith, now = Date.now() }) {
  const { feedback: open } = await (await request('GET', '/feedback?status=open')).json();
  for (const feedback of open) await reportSilentSession(feedback, { request, claudeSessionWith, now });
  const { feedback: next } = await (await request('GET', '/next')).json();
  if (!next) return null;
  await request('POST', `/feedback/${next.id}/start`, await startSession(next));
  return next.id;
}

/** A signed-out `claude --bg` still reports success, then sits waiting for a login. */
async function requireSignedIn(claude) {
  const { stdout } = await run(claude, ['auth', 'status', '--json']).catch((error) => error);
  if (!JSON.parse(stdout || '{}').loggedIn) throw new Error(`${claude} is not signed in; run "auth login" with it.`);
}

async function claudeSessionWith(claudeSession) {
  const { stdout } = await run(process.env.CLAUDE_BIN || 'claude', ['agents', '--json', '--all'], { timeout: 30_000 });
  return JSON.parse(stdout).find(({ id }) => id === claudeSession);
}

const readJsonFile = async (path) => JSON.parse(await readFile(path, 'utf8').catch(() => '{}'));

/**
 * The project's MCP servers the user has not approved yet. Claude Code asks about
 * each before a session begins, and nobody is there to answer a background one.
 */
export async function unapprovedMcpServers(projectDir, home = homedir()) {
  const { mcpServers = {} } = await readJsonFile(join(projectDir, '.mcp.json'));
  const settings = await Promise.all([
    join(home, '.claude/settings.json'),
    join(projectDir, '.claude/settings.json'),
    join(projectDir, '.claude/settings.local.json'),
  ].map(readJsonFile));
  if (settings.some(({ enableAllProjectMcpServers }) => enableAllProjectMcpServers)) return [];
  const approved = settings.flatMap(({ enabledMcpjsonServers = [] }) => enabledMcpjsonServers);
  return Object.keys(mcpServers).filter((name) => !approved.includes(name));
}

const reviewTools = ['mcp__feedback__review_designs', 'mcp__feedback__review_build'];

/**
 * What a session for `feedback` is told: how to handle feedback, then how to take
 * it through its reviews when it is design-first. The app's name and message stay
 * out, so the session reads them as feedback and not as instructions.
 */
export async function sessionInstructions({ id, designFirst }, { promptPath, designFirstPromptPath, copyFolder }) {
  const prompts = await Promise.all((designFirst ? [promptPath, designFirstPromptPath] : [promptPath])
    .map((path) => readFile(path, 'utf8')));
  return [
    ...prompts.map((prompt) => prompt.trim()),
    ...(copyFolder ? [`Your copy of the code: ${copyFolder}`] : []),
    `Feedback id: ${id}`,
  ].join('\n\n');
}

/**
 * Settings for one feedback session alone: it reports its progress and what is
 * said in it, and Remote
 * Control lists it in the Claude app, where it can be followed and answered.
 * `ownerSettings` adds to these; it cannot replace `hooks` or Remote Control.
 * It goes without `leftOutMcpServers`, and without the tools for design and build
 * reviews unless the feedback is design-first.
 */
export function feedbackSessionSettings(hookPath, { id, designFirst }, ownerSettings = {}, leftOutMcpServers = []) {
  const report = (more) => [{ ...more, hooks: [{ type: 'command', command: `"${hookPath}" ${id}`, async: true }] }];
  const [reply] = report();
  // Lets it wake the session that stopped, when the user has added something.
  reply.hooks[0].asyncRewake = true;
  return JSON.stringify({
    ...ownerSettings,
    remoteControlAtStartup: true,
    permissions: {
      ...ownerSettings.permissions,
      deny: [...(ownerSettings.permissions?.deny ?? []), ...(designFirst ? [] : reviewTools)],
    },
    disabledMcpjsonServers: [...(ownerSettings.disabledMcpjsonServers ?? []), ...leftOutMcpServers],
    hooks: { PreToolUse: report(), UserPromptSubmit: report(), PostToolUse: report({ matcher: 'AskUserQuestion' }), Stop: [reply] },
  });
}

/**
 * Runs FEEDBACK_COPY_COMMAND, which gives each session a copy of the code (see
 * the README), and resolves to what it printed.
 */
const runCopyCommand = async (...args) =>
  (await run(process.env.FEEDBACK_COPY_COMMAND, args, { timeout: 10 * 60_000 })).stdout.trim();

async function startClaudeSession(feedback) {
  const claude = process.env.CLAUDE_BIN || 'claude';
  await requireSignedIn(claude);
  const copyFolder = process.env.FEEDBACK_COPY_COMMAND && await runCopyCommand('make', feedback.id);
  const instructions = await sessionInstructions(feedback, {
    promptPath: requireEnv('FEEDBACK_SESSION_PROMPT'),
    designFirstPromptPath: requireEnv('FEEDBACK_DESIGN_FIRST_PROMPT'),
    copyFolder,
  });
  const ownerSettings = process.env.FEEDBACK_SESSION_SETTINGS
    ? JSON.parse(await readFile(process.env.FEEDBACK_SESSION_SETTINGS, 'utf8'))
    : {};
  const projectDir = requireEnv('FEEDBACK_SESSION_DIR');
  const leftOutMcpServers = await unapprovedMcpServers(projectDir);
  if (leftOutMcpServers.length > 0) console.log(`Leaving out MCP servers not approved yet: ${leftOutMcpServers.join(', ')}`);
  const { stdout } = await run(
    claude,
    ['--bg', '--name', sessionNameOf(feedback), '--permission-mode', 'auto',
      '--settings', feedbackSessionSettings(requireEnv('FEEDBACK_PROGRESS_HOOK'), feedback, ownerSettings, leftOutMcpServers),
      instructions],
    { cwd: projectDir, timeout: 60_000 },
  );
  console.log(stdout.trim());
  // "backgrounded · d4c23ad2 · Feedback 90046015"
  const [claudeSession] = stdout.match(/\b[0-9a-f]{8}\b/) ?? [];
  return { claudeSession, isIsolated: Boolean(copyFolder) };
}

/** Removes the copies of feedback that is done with. */
async function pruneCopies(request) {
  const { feedback } = await (await request('GET', '/feedback?status=all')).json();
  const inUse = feedback.filter(({ status, resolvedAt }) =>
    status !== 'resolved' || Date.now() - Date.parse(resolvedAt) < windsUpWithinMs);
  const removed = await runCopyCommand('prune', ...inUse.map(({ id }) => id));
  if (removed) console.log(removed);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const request = feedbackClient({
    urls: requireEnv('FEEDBACK_URLS'),
    password: requireEnv('FEEDBACK_PASSWORD'),
  });
  try {
    let id;
    while ((id = await startNextSession({ request, startSession: startClaudeSession, claudeSessionWith }))) {
      console.log(`${new Date().toISOString()} started a session for ${id}`);
    }
    if (process.env.FEEDBACK_COPY_COMMAND) await pruneCopies(request);
  } catch (error) {
    console.error(`${new Date().toISOString()} ${error.stderr?.trim() || error.stdout?.trim() || error.message}`);
    process.exitCode = 1;
  }
}
