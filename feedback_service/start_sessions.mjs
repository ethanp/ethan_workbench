#!/usr/bin/env node
// Finds a Claude Code session for each piece of feedback that waits for one: a
// session already at work that it fits (see session_router.mjs), the one that asked
// the review the user has answered (see continued_session.mjs), or a new one.
// First stops those the user asked to have stopped, and interrupts those asked
// to read a follow-up now. One pass over all that can
// start now; see the README for when to run it and for its settings.
import { execFile } from 'node:child_process';
import { constants, existsSync } from 'node:fs';
import { open, readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { limits, reasonToHold } from '../factory/factory_hold.mjs';
import { tellOfInterrupt, unreadFollowUps } from './conversation.mjs';
import { answeredReview, isContinued, latestSessionOf, sessionNameOf, sessionToContinue, tellOfAnswer } from './continued_session.mjs';
import { feedbackClient, requireEnv } from './feedback_client.mjs';
import { canJoin, chooseSession, joinableSessions } from './session_router.mjs';
import { lastModelRequestAt } from './token_usage.mjs';
import { UnreportedStarts } from './unreported_starts.mjs';

const run = promisify(execFile);

/** A session that works has reported its first tool call by then. */
const beginsWithinMs = 2 * 60 * 1000;

/** Its own report of how it ended has arrived by then, if one is coming. */
const reportsEndWithinMs = 2 * 60 * 1000;

/**
 * Feedback given to a session at work is read at its next step. One that ended
 * just then is woken for it by now, or never will be.
 */
const wakesWithinMs = 30 * 1000;

/** Longer than nearly any one step. Past it, a new session is quicker. */
const readsWithinMs = 10 * 60 * 1000;

/** Its copy stays this long after it resolved its feedback, while it winds up. */
const windsUpWithinMs = 10 * 60 * 1000;

export const stuckStep = 'Stuck before it began. It waits for you on the Mac';

/**
 * Tells the service what a session cannot say itself: that it ended before it
 * did anything, waits at a prompt only the user can answer, or was cut off.
 */
async function reportSilentSession(feedback, { request, claudeSessionWith, stopSession, now }) {
  const { id, status, claudeSession, sessionStartedAt, progress } = feedback;
  if (status !== 'working' || !claudeSession) return;
  if (feedback.isNewToSession) {
    const unreadFor = now - Date.parse(sessionStartedAt);
    if (unreadFor < wakesWithinMs) return;
    const isAtWork = (await claudeSessionWith(claudeSession))?.state === 'working';
    if (!isAtWork || unreadFor > readsWithinMs) await request('POST', `/feedback/${id}/hand-back`);
    return;
  }
  const hasBegun = progress && progress.step !== stuckStep;
  const quietSince = Date.parse(hasBegun ? progress.updatedAt : sessionStartedAt);
  if (now - quietSince < (hasBegun ? reportsEndWithinMs : beginsWithinMs)) return;
  if (!hasBegun && isContinued(feedback)) {
    // Over for certain before a new session gets the answer, so that only one acts on it.
    await stopSession(claudeSession);
    await request('POST', `/feedback/${id}/never-began`);
    return;
  }
  const session = await claudeSessionWith(claudeSession);
  const isOver = isOverIn(session);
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
 * Claude Code calls a session `done` once its turn ends, also while the background
 * work that will resume it still runs: it reads as `busy` for as long as that does.
 */
const isOverIn = (session) => !session || ['failed', 'stopped'].includes(session.state)
  || (session.state === 'done' && session.status !== 'busy');

/**
 * Stops the session the user asked to have stopped, and tells the service once
 * it is over. One that would not stop is tried again on the next pass. A session
 * that has yet to read the item is at work on something else, and goes on.
 */
async function stopAsAsked({ id, claudeSession, isNewToSession }, { request, stopSession, claudeSessionWith }) {
  if (isNewToSession) {
    await request('POST', `/feedback/${id}/hand-back`);
    return;
  }
  // Refuses a session that is over already, which is as good.
  await stopSession(claudeSession).catch((error) => console.error(`Could not stop ${claudeSession}: ${error.message}`));
  if (isOverIn(await claudeSessionWith(claudeSession))) await request('POST', `/feedback/${id}/stopped`);
}

/**
 * Cuts off what the session on `feedback` runs and continues that session, so it
 * reads the follow-up at once and keeps everything it knows. A session that
 * cannot be continued reads as stopped, and a new one then takes the items.
 */
async function interruptForFollowUp(feedback, sharing, { request, stopSession, resumeSession, claudeSessionWith }) {
  const { id, claudeSession } = feedback;
  await stopSession(claudeSession).catch((error) => console.error(`Could not stop ${claudeSession}: ${error.message}`));
  const session = await claudeSessionWith(claudeSession);
  // Still going: tried again on the next pass.
  if (session && !isOverIn(session)) return;
  const unread = sharing.filter((item) => unreadFollowUps(item).length > 0).map((item) => item.id);
  try {
    if (!session) throw new Error('Claude Code no longer lists it');
    await resumeSession(session, `${tellOfInterrupt} It is on: ${unread.join(', ')}`);
  } catch (error) {
    console.error(`Could not continue ${claudeSession}: ${error.message}`);
    for (const item of sharing) {
      await request('POST', `/feedback/${item.id}/progress`, { step: 'Interrupted, and its session could not be continued', hasStopped: true });
    }
  }
  await request('POST', `/feedback/${id}/interrupted`);
}

/**
 * Takes off Claude Code's list the sessions that are done for good: each handed
 * an item to the user for a review, and another session has since gone on with
 * it. One still in the middle of a turn, or with another item open, stays, and so
 * does the last one of an item: it may have handed over more than once, and goes
 * on when the user answers.
 */
async function removeSupersededSessions(all, { claudeSessions, removeSession }) {
  const stillNeeded = new Set(all.filter(({ status }) => status !== 'resolved').map(({ claudeSession }) => claudeSession));
  const sessions = await claudeSessions();
  const superseded = new Set(all.flatMap((feedback) => {
    const latest = latestSessionOf(feedback, sessions);
    return (feedback.supersededSessions ?? []).filter((claudeSession) => claudeSession !== latest?.id);
  }));
  for (const claudeSession of superseded) {
    if (stillNeeded.has(claudeSession)) continue;
    const session = sessions.find(({ id }) => id === claudeSession);
    if (!session || session.state === 'working') continue;
    await removeSession(claudeSession).catch((error) => console.error(`Could not remove ${claudeSession}: ${error.message}`));
  }
}

/**
 * Has `session`, which asked the review the user answered, go on with `feedback`.
 * Resolves to whether it did; when not, it is stopped, and a new one can start.
 */
async function continueSession(feedback, session, { request, stopSession, resumeSession }) {
  const { id: claudeSession, isIsolated } = session;
  try {
    await stopSession(claudeSession);
  } catch (error) {
    // It has not been told of the answer, so a new session does not compete with it.
    console.error(`Could not stop ${claudeSession} to continue it: ${error.message}`);
    return false;
  }
  // Recorded before it is woken: should this pass end in between, the next ones find
  // a session that never began, and not an answer that two sessions could take.
  await request('POST', `/feedback/${feedback.id}/start`, { claudeSession, isIsolated });
  try {
    await resumeSession(session, tellOfAnswer(feedback));
    return true;
  } catch (error) {
    console.error(`Could not continue ${claudeSession}: ${error.message}`);
    // It may have begun all the same.
    await stopSession(claudeSession);
    await request('POST', `/feedback/${feedback.id}/never-began`);
    return false;
  }
}

/**
 * Finds a session for what comes next, and resolves to `{ id, claudeSession,
 * reason?, isContinued? }`, with the reason when that session was already at work,
 * and `isContinued` when it goes on after a review it asked, or to
 * `{ id, isAsked: true }` when the user was asked which session takes it. Resolves
 * to null when nothing can start.
 *
 * `startSession(feedback)` resolves to `{ claudeSession, isIsolated }`, the
 * session's id for Claude Code and whether it works in a copy of its own; it must
 * reject if no session began, and the feedback then waits for the next pass.
 * `chooseSession(feedback, sessions)` resolves as routeFrom in session_router.mjs
 * does. `shareCopy(feedback, other)` lets it into the copy
 * that `other` has. `claudeSessionWith(id)` resolves to that session's
 * `{ id, sessionId, state }`, or undefined. `resumeSession(session, prompt)`
 * continues a stopped one under the same id, and rejects if it cannot.
 * `stopSession(id)` resolves once it no longer runs, and rejects if it still does.
 * `claudeSessions()` resolves to all that Claude Code lists. `reasonNotToStart`
 * takes what reasonNotToStartSession does. `sessionToContinue(feedback,
 * now)` resolves to the session that goes on with it, `{ id, sessionId, isIsolated }`, or null.
 */
export async function startNextSession({ request, startSession, chooseSession, shareCopy, claudeSessions, claudeSessionWith, sessionToContinue, stopSession, resumeSession, removeSession, reasonNotToStart = async () => null, now = Date.now() }) {
  const feedbackWith = async (status) => (await (await request('GET', `/feedback?status=${status}`)).json()).feedback;
  const all = await feedbackWith('all');
  await removeSupersededSessions(all, { claudeSessions, removeSession });
  const open = all.filter(({ status }) => status !== 'resolved');
  // Items that share a session are interrupted by one stop and continue.
  const interrupted = new Set();
  for (const feedback of open) {
    if (feedback.stopRequestedAt) await stopAsAsked(feedback, { request, stopSession, claudeSessionWith });
    else if (interrupted.has(feedback.claudeSession)) continue;
    else if (feedback.isInterruptDue) {
      interrupted.add(feedback.claudeSession);
      const sharing = open.filter(({ claudeSession }) => claudeSession === feedback.claudeSession);
      await interruptForFollowUp(feedback, sharing, { request, stopSession, resumeSession, claudeSessionWith });
    } else {
      await reportSilentSession(feedback, { request, claudeSessionWith, stopSession, now })
        .catch((error) => console.error(`Could not settle ${feedback.id}: ${error.message}`));
    }
  }
  const { feedback: next } = await (await request('GET', '/next')).json();
  if (!next) return null;
  const isAtWork = async (claudeSession) => (await claudeSessionWith(claudeSession))?.state === 'working';
  const sessionsToJoin = async () => joinableSessions(await feedbackWith('open'), isAtWork);

  const join = async ({ claudeSession, items }, reason) => {
    await shareCopy(next, items[0]);
    await request('POST', `/feedback/${next.id}/start`, { claudeSession, isIsolated: true, hasJoined: true, joinReason: reason });
    return { id: next.id, claudeSession, reason };
  };

  try {
    // Asked about already, so what was picked holds, if that session can still take it.
    if (next.route?.claudeSession) {
      const picked = (await sessionsToJoin()).find(({ claudeSession }) => claudeSession === next.route.claudeSession);
      if (picked) return await join(picked, 'You picked it.');
      await request('POST', `/feedback/${next.id}/conversation`, {
        from: 'claude',
        text: 'The session you picked could no longer take it, so it gets one of its own.',
      });
    } else if (!next.route && canJoin(next)) {
      const joinable = await sessionsToJoin();
      if (joinable.length > 0) {
        const { session, reason, doubt } = await chooseSession(next, joinable);
        if (session) return await join(session, reason);
        if (doubt) {
          await request('POST', `/feedback/${next.id}/route-question`, doubt);
          return { id: next.id, isAsked: true };
        }
      }
    }
  } catch (error) {
    // A session of its own is always right, only dearer.
    console.error(`Could not give ${next.id} to a session at work: ${error.stderr?.trim() || error.message}`);
  }
  const holdReason = await reasonNotToStart(new Set(open.map(({ claudeSession }) => claudeSession)), { isAnswer: Boolean(answeredReview(next)) });
  if (holdReason) {
    console.log(`${new Date().toISOString()} ${next.id} waits: ${holdReason}`);
    return null;
  }
  const asker = await sessionToContinue(next, now);
  if (asker && await continueSession(next, asker, { request, stopSession, resumeSession })) {
    return { id: next.id, claudeSession: asker.id, isContinued: true };
  }
  const started = await startSession(next);
  await request('POST', `/feedback/${next.id}/start`, started);
  return { id: next.id, claudeSession: started?.claudeSession };
}

/** A signed-out `claude --bg` still reports success, then sits waiting for a login. */
async function requireSignedIn(claude) {
  const { stdout } = await run(claude, ['auth', 'status', '--json']).catch((error) => error);
  if (!JSON.parse(stdout || '{}').loggedIn) throw new Error(`${claude} is not signed in; run "auth login" with it.`);
}

async function claudeSessions() {
  const { stdout } = await run(process.env.CLAUDE_BIN || 'claude', ['agents', '--json', '--all'], { timeout: 30_000 });
  return JSON.parse(stdout);
}

const claudeSessionWith = async (claudeSession) => (await claudeSessions()).find(({ id }) => id === claudeSession);

/** How long a session that has only just started can read as blocked. */
const startsWithinMs = 5 * 60_000;

/**
 * Whether a session counts against the limit on those working at once. One just
 * started need not read as working yet; one blocked for longer waits for the
 * user and costs the Mac nothing. One waiting for the release train or a deploy
 * keeps its place, as it goes on by itself. Claude Code can go on calling a session
 * `working` for hours after its last turn, so an idle one counts only while
 * `sessionsWithOpenItems`, the ids of those with unresolved feedback, has it.
 */
export function takesASlot(session, sessionsWithOpenItems, now) {
  if (!session.name?.startsWith('Feedback ') || isOverIn(session)) return false;
  if (now - session.startedAt < startsWithinMs) return true;
  if (session.status === 'idle' && !sessionsWithOpenItems.has(session.id)) return false;
  return session.state !== 'blocked';
}

/**
 * Why no session can start or go on now, or null. The limit on sessions at work
 * is on taking up new work: what goes on from the user's answer (`isAnswer`)
 * does not wait for a place, only for the factory's own holds.
 */
export async function reasonNotToStartSession(sessionsWithOpenItems, { isAnswer, sessions = claudeSessions, reasonFactoryHolds = reasonToHold }) {
  if (!isAnswer) {
    const working = (await sessions()).filter((session) => takesASlot(session, sessionsWithOpenItems, Date.now()));
    if (working.length >= limits.workingFeedbackSessions) return `${working.length} feedback sessions are already working.`;
  }
  return reasonFactoryHolds();
}

/** Measured at 1 to 3 seconds. */
const exitsWithinMs = 20_000;

function isRunning(pid) {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}

/**
 * Resolves once the session's process is gone, and rejects if it stays.
 * `claude stop` returns before that, and until then `--resume` starts a copy of the
 * session instead of continuing it.
 */
async function stopSession(claudeSession) {
  const { pid } = (await claudeSessionWith(claudeSession)) ?? {};
  await run(process.env.CLAUDE_BIN || 'claude', ['stop', claudeSession], { timeout: 30_000 }).catch((error) => {
    // Refuses one that is over already.
    if (pid) throw error;
  });
  const givesUpAt = Date.now() + exitsWithinMs;
  while (pid && isRunning(pid)) {
    if (Date.now() > givesUpAt) throw new Error('its process is still running');
    await sleep(100);
  }
}

/** Where Claude Code keeps the conversation of a session. */
const transcriptOf = ({ cwd, sessionId }) =>
  join(homedir(), '.claude/projects', cwd.replace(/[^A-Za-z0-9]/g, '-'), `${sessionId}.jsonl`);

/** As startNextSession takes it. */
async function askerOf(feedback, now) {
  const session = await sessionToContinue(feedback, {
    sessions: await claudeSessions(),
    lastRequestAt: (listed) => lastModelRequestAt(transcriptOf(listed)),
    now,
  });
  return session && { ...session, isIsolated: Boolean(process.env.FEEDBACK_COPY_COMMAND) };
}

/** Its conversation is kept: `claude --resume` still lists it. */
const removeSession = (claudeSession) =>
  run(process.env.CLAUDE_BIN || 'claude', ['rm', claudeSession], { timeout: 30_000 });

/**
 * Continues a stopped background session under its id. It keeps its own saved
 * options; passing any would start a copy of it instead.
 */
async function resumeSession({ id, sessionId }, prompt) {
  const claude = process.env.CLAUDE_BIN || 'claude';
  const { stdout } = await run(claude, ['--bg', '--resume', sessionId, prompt], { cwd: requireEnv('FEEDBACK_SESSION_DIR'), timeout: 60_000 });
  console.log(stdout.trim());
  const [continued] = stdout.match(/\b[0-9a-f]{8}\b/) ?? [];
  if (continued === id) return;
  if (continued) await run(claude, ['stop', continued], { timeout: 30_000 });
  throw new Error(`Claude Code started ${continued ?? 'nothing'} instead`);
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

/** In a copy: a link to the one an earlier session shared (see feedback_copy.mjs). */
const earlierCopy = 'earlier_copy';

const reviewTools = ['mcp__feedback__review_designs', 'mcp__feedback__review_build'];

/**
 * What a session for `feedback` is told: how to handle feedback, then how to take it
 * through its reviews when it is design-first. The app's name and the messages stay
 * out, so the session reads them as feedback and not as instructions.
 */
export async function sessionInstructions(feedback, { promptPath, designFirstPromptPath, copyFolder }) {
  const prompts = await Promise.all((feedback.designFirst ? [promptPath, designFirstPromptPath] : [promptPath])
    .map((path) => readFile(path, 'utf8')));
  return [
    ...prompts.map((prompt) => prompt.trim()),
    ...(copyFolder ? [`Your copy of the code: ${copyFolder}`] : []),
    ...(copyFolder && existsSync(join(copyFolder, earlierCopy))
      ? [`An earlier session had this item together with others. What it left unfinished is in ${join(copyFolder, earlierCopy)}. ` +
        'Take over from there only what belongs to this item, and change nothing in that folder.']
      : []),
    `Feedback id: ${feedback.id}`,
  ].join('\n\n');
}

// A bare `flutter test` takes no test slot; `agent_work/timed_test_run.mjs` does.
const testsOutsideTheSlots = ['flutter', '/opt/homebrew/bin/flutter', '/opt/homebrew/share/flutter/bin/flutter']
  .map((flutter) => `Bash(${flutter} test:*)`);

/**
 * Settings for the session of `feedback` alone: it reports its progress and what is
 * said in it, and Remote
 * Control lists it in the Claude app, where it can be followed and answered.
 * `ownerSettings` adds to these; it cannot replace `hooks` or Remote Control.
 * It goes without `leftOutMcpServers`, and without the tools for design and build
 * reviews unless the feedback is design-first.
 */
export function feedbackSessionSettings(hookPath, feedback, ownerSettings = {}, leftOutMcpServers = []) {
  const report = (more) => [{ ...more, hooks: [{ type: 'command', command: `"${hookPath}" ${feedback.id}`, async: true }] }];
  const [reply] = report();
  // Lets it wake the session that stopped, when there is something new for it.
  reply.hooks[0].asyncRewake = true;
  return JSON.stringify({
    ...ownerSettings,
    remoteControlAtStartup: true,
    permissions: {
      ...ownerSettings.permissions,
      deny: [
        ...(ownerSettings.permissions?.deny ?? []),
        ...(feedback.designFirst ? [] : reviewTools),
        ...testsOutsideTheSlots,
      ],
    },
    disabledMcpjsonServers: [...(ownerSettings.disabledMcpjsonServers ?? []), ...leftOutMcpServers],
    hooks: { PreToolUse: report(), UserPromptSubmit: report(), PostToolUse: report(), PostToolUseFailure: report(), Stop: [reply] },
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

/**
 * Starts a session for `feedback`, unless an earlier pass started one and ended
 * before the service heard of it: that one is reported instead.
 */
async function startOrReportSession(feedback, unreportedStarts) {
  const begunAt = await unreportedStarts.begunAt(feedback.id);
  const running = begunAt && (await claudeSessions()).find((session) =>
    session.name === sessionNameOf(feedback) && session.startedAt >= begunAt && !isOverIn(session));
  if (running) return { claudeSession: running.id, isIsolated: Boolean(process.env.FEEDBACK_COPY_COMMAND) };
  await unreportedStarts.begin(feedback.id);
  return startClaudeSession(feedback);
}

/** Removes the copies of feedback that is done with. */
async function pruneCopies(request) {
  const { feedback } = await (await request('GET', '/feedback?status=all')).json();
  const inUse = feedback.filter(({ status, resolvedAt }) =>
    status !== 'resolved' || Date.now() - Date.parse(resolvedAt) < windsUpWithinMs);
  const removed = await runCopyCommand('prune', ...inUse.map(({ id }) => id));
  if (removed) console.log(removed);
}

/**
 * Resolves once this process is the only one on the machine making a pass, to the
 * handle that keeps it so. Two passes at once would both read an item as waiting
 * and each start a session for it. The kernel drops the lock with the process, so
 * a pass that crashed leaves nothing behind.
 */
async function waitForOtherPasses() {
  // Node does not name macOS's O_EXLOCK, and elsewhere the number means nothing.
  if (process.platform !== 'darwin') throw new Error('start_sessions.mjs needs macOS to keep two passes apart.');
  const path = join(homedir(), '.feedback-start-sessions.lock');
  const exclusiveLock = constants.O_RDWR | constants.O_CREAT | 0x20;
  try {
    return await open(path, exclusiveLock | constants.O_NONBLOCK);
  } catch (error) {
    if (error.code !== 'EAGAIN') throw error;
    console.log(`${new Date().toISOString()} waiting for another pass to end`);
    return open(path, exclusiveLock);
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const request = feedbackClient({
    urls: requireEnv('FEEDBACK_URLS'),
    password: requireEnv('FEEDBACK_PASSWORD'),
  });
  let passLock;
  try {
    passLock = await waitForOtherPasses();
    const unreportedStarts = new UnreportedStarts(join(homedir(), '.feedback-unreported-starts.json'));
    // The service heard of these after all, though its answer was lost.
    const { feedback: all } = await (await request('GET', '/feedback?status=all')).json();
    await unreportedStarts.forget(all.filter(({ claudeSession }) => claudeSession).map(({ id }) => id));
    const claude = process.env.CLAUDE_BIN || 'claude';
    let found;
    while ((found = await startNextSession({
      request,
      startSession: (feedback) => startOrReportSession(feedback, unreportedStarts),
      chooseSession: (feedback, sessions) => chooseSession(feedback, sessions, { claude }),
      shareCopy: (feedback, other) => runCopyCommand('join', feedback.id, other.id),
      claudeSessions,
      claudeSessionWith,
      sessionToContinue: askerOf,
      stopSession,
      resumeSession,
      removeSession,
      reasonNotToStart: reasonNotToStartSession,
    }))) {
      const { id, claudeSession, reason, isAsked, isContinued: goesOn } = found;
      const did = isAsked ? `asked which session takes ${id}`
        : reason ? `gave ${id} to session ${claudeSession}: ${reason}`
        : goesOn ? `continued session ${claudeSession} on the answer to ${id}` : `started a session for ${id}`;
      console.log(`${new Date().toISOString()} ${did}`);
      if (claudeSession) await unreportedStarts.forget([id]);
    }
    if (process.env.FEEDBACK_COPY_COMMAND) {
      await pruneCopies(request);
      const isIdle = !(await claudeSessions()).some(({ name, state }) => name?.startsWith('Feedback ') && state === 'working');
      if (isIdle) await runCopyCommand('deploy-deferred');
    }
  } catch (error) {
    console.error(`${new Date().toISOString()} ${error.stderr?.trim() || error.stdout?.trim() || error.message}`);
    process.exitCode = 1;
  } finally {
    await passLock?.close();
  }
}
