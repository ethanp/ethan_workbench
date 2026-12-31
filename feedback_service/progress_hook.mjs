#!/usr/bin/env node
// Claude Code hook for a session that handles feedback: tells the
// service what the session is doing and what the user and it say to each other,
// so the app can show both, and tells the session when the user adds a
// follow-up or when it is given more feedback. The session starter registers it for that session only:
//
//   PreToolUse, Stop                progress, and a reply; what is new comes back
//   PostToolUse, PostToolUseFailure what a command proved; for AskUserQuestion,
//                                   what the user answered, wherever they did
//   UserPromptSubmit                what the user typed into the session
//
//   progress_hook.mjs <id of the feedback it was started for>
//
// Takes the settings listed in feedback_client.mjs, and FEEDBACK_CODE_ROOT, the
// Active/ folder, under which the session's copy of the code is.
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { existsSync } from 'node:fs';
import { readFile, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { basename, join } from 'node:path';
import { text } from 'node:stream/consumers';
import { commandMatching, commandsIn, isTestCommand } from '../agent_work/command_evidence.mjs';
import { unreadFollowUps } from './conversation.mjs';
import { feedbackClient, requireEnv } from './feedback_client.mjs';
import { modelCallsOf, tokensOf } from './token_usage.mjs';

const maxStepLength = 120;
const maxNoteLength = 600;
const tellOfFollowUp =
  'The user added a follow-up to this feedback from Workbench. Read it now with the feedback MCP\'s get_feedback, ' +
  'and do what it asks before you hand over or resolve anything.';
const tellOfNewFeedback =
  'You were given another piece of feedback to handle in this session, in the same copy of the code. Bring what you are ' +
  'in the middle of to a point where you can leave it, then read the new one with the feedback MCP\'s get_feedback and ' +
  'go on as "Several items at once" in your instructions says. If it does not fit this session, call hand_back_feedback ' +
  'before you change anything for it.';

const tellOfJoined =
  'Another item is now worked on as one with yours: its work is yours to do. Read it with the feedback MCP\'s ' +
  'get_feedback, give its steps in your plan its id, and resolve it before yours, or split_feedback it off.';

const shippingCommand = commandMatching(
  String.raw`(?:git(?:\s+-[Cc]\s+\S+)*\s+(?:commit|push)(?![\w-])|\S*workbench\s+(?:deploy|wait)(?![\w-])|(?:(?:bash|sh|zsh)\s+)?\S*\b(?:deploy\.sh\b|feedback-copy\.sh\s+ship\b))`,
);
/** Programs that only look, so a command of nothing but these is reading. */
const readingProgram = /^(?:cd|ls|cat|head|tail|wc|rg|grep|find|sed -n|sort|uniq|echo|pwd|git(?: -C \S+)? (?:log|diff|status|show))(?![\w-])/;

/** Memory notes and scratch files are written at any point, and fix nothing. */
const isSessionFile = (path) =>
  path.startsWith(`${homedir()}/.claude/`) || /^\/(private\/)?(tmp|var\/folders)\//.test(path);

/** What a tool call spends its time on, or undefined when that is nothing to tell. */
function activityOf(tool, input) {
  if (['Edit', 'Write', 'NotebookEdit'].includes(tool)) {
    return isSessionFile(input.file_path ?? input.notebook_path) ? undefined : 'changing';
  }
  if (tool === 'mcp__workbench__deploy') return 'shipping';
  if (tool === 'AskUserQuestion') return 'waiting';
  if (['Read', 'Grep', 'Glob', 'WebSearch', 'WebFetch'].includes(tool)) return 'reading';
  if (tool !== 'Bash') return undefined;
  const commands = commandsIn(input.command);
  if (shippingCommand.test(commands)) return 'shipping';
  if (isTestCommand(input.command)) return 'testing';
  const programs = commands.split(/[;&|\n]+/).map((part) => part.trim()).filter(Boolean);
  return programs.every((program) => readingProgram.test(program)) ? 'reading' : 'running';
}

function stepOf(tool, input) {
  if (input.description) return input.description;
  if (tool === 'Bash') return `Running ${input.command.split('\n')[0]}`;
  if (input.file_path) return `${tool === 'Read' ? 'Reading' : 'Editing'} ${basename(input.file_path)}`;
  return `Using ${tool.split('__').at(-1).replaceAll('_', ' ')}`;
}

/** The last thing the session said, in its own words, and when. */
async function latestSaid() {
  const transcript = await readFile(event.transcript_path, 'utf8').catch(() => '');
  for (const line of transcript.split('\n').reverse()) {
    if (!line.includes('"type":"text"')) continue;
    const { type, message, timestamp } = JSON.parse(line);
    const said = type === 'assistant' && message.content.findLast((part) => part.type === 'text')?.text.trim();
    if (said) return { note: said.slice(-maxNoteLength), saidAt: timestamp };
  }
  return {};
}

/** What FEEDBACK_COPY_COMMAND, which keeps the sessions' copies of the code, printed as JSON. */
const askCopies = async (...args) => JSON.parse((await promisify(execFile)(
  process.env.FEEDBACK_COPY_COMMAND, args, { maxBuffer: 64 * 1024 * 1024 },
)).stdout);

const copyFolderOf = (id) => join(process.env.FEEDBACK_CODE_ROOT, '.feedback_copies', id.slice(0, 8));

/** An item of the session's that has its copy of the code; undefined when it has none. */
async function itemWithCopy() {
  if (!process.env.FEEDBACK_COPY_COMMAND) return undefined;
  // Any will do: they share the copy. An item resolved a while ago has left it.
  return (await itsFeedback()).map((feedback) => feedback.id).find((id) => existsSync(join(copyFolderOf(id), '.complete')));
}

/**
 * That `feedback`'s work is on main, once the copy's record says so. Read at
 * every report: the release train lands it while the ship runs in the
 * background, so no one command's end shows it.
 */
async function landingOf(feedback) {
  if (feedback.progress?.landedAt) return {};
  const id = await itemWithCopy();
  if (!id) return {};
  const { hasLanded, landedInputs } = await askCopies('landing', id, feedback.startedAt);
  if (!hasLanded) return {};
  return { hasLanded, ...(landedInputs ? { landedInputs } : {}) };
}

const event = JSON.parse(await text(process.stdin));
const request = feedbackClient({
  urls: requireEnv('FEEDBACK_URLS'),
  password: requireEnv('FEEDBACK_PASSWORD'),
});
const [startedFor] = process.argv.slice(2);
const report = (id, part, body) => request('POST', `/feedback/${id}/${part}`, body);

const isIts = ({ claudeSession }) => Boolean(claudeSession && event.session_id?.startsWith(claudeSession));

/**
 * What it was started for, which it may have closed, and what else it has open,
 * as they stand now. The service knows what it was given since it started.
 */
async function itsFeedback() {
  const [first, { feedback: open }] = await Promise.all(
    [`/feedback/${startedFor}`, '/feedback?status=open'].map(async (path) => (await request('GET', path)).json()),
  );
  return [first, ...open.filter((feedback) => feedback.id !== startedFor && isIts(feedback))];
}

const isAnothers = (feedback) => Boolean(feedback.claudeSession && event.session_id) && !isIts(feedback);

/**
 * Not what it closed, even if the user reopened it since: that gets a new
 * session. Nor what it was given and has not read yet.
 */
const isWorkingOn = (feedback) => Boolean(feedback.sessionStartedAt) && !isAnothers(feedback) && !feedback.isNewToSession;

/** Keeps `message` with what the session works on, or once that is all closed, with what it closed. */
async function reportMessage(message) {
  const all = await itsFeedback();
  const open = all.filter(isWorkingOn);
  const about = open.length > 0 ? open : all.filter((feedback) => !isAnothers(feedback));
  await Promise.all(about.map(({ id }) => report(id, 'conversation', message)));
}

/** What the user typed into the session; null for what the machine put there. */
function typedByUser(prompt) {
  const typed = prompt.replace(/<!--[\s\S]*?-->/g, '').trim();
  const isFromMachine = /^(<[a-z]|Another Claude session sent|\/\w+$)/.test(typed)
    || typed.includes(`Feedback id: ${startedFor}`) || typed.includes('The user answered from Workbench.')
    || typed.includes(tellOfFollowUp) || typed.includes(tellOfNewFeedback) || typed.includes(tellOfJoined)
    || /\n\nFeedback id: [0-9a-f]{8}/.test(typed);
  return typed && !isFromMachine ? typed : null;
}

async function reportSaid() {
  if (event.hook_event_name === 'UserPromptSubmit') {
    const text = typedByUser(event.prompt);
    if (text) await reportMessage({ from: 'user', text });
    return;
  }
  const { answers } = event.tool_response ?? {};
  for (const [question, text] of Object.entries(answers ?? event.tool_input.answers ?? {})) {
    if (text) await reportMessage({ from: 'user', question, text });
  }
  // The dialog is closed: the time it was open was the user's, and no longer.
  await Promise.all((await itsFeedback()).filter(isWorkingOn).map(({ id }) => report(id, 'progress', {
    step: 'Reading your answer',
    activity: 'reading',
  })));
}

async function reportProgress() {
  const isStop = event.hook_event_name === 'Stop';
  const reply = event.last_assistant_message?.trim();
  const said = isStop ? (reply ? { note: reply.slice(-maxNoteLength) } : {}) : await latestSaid();
  // A turn that ends with background work or a wakeup pending is resumed by it,
  // so the session has not stopped and nothing is needed from the user.
  const isWaitingOnItsOwnWork = isStop && [...(event.background_tasks ?? []), ...(event.session_crons ?? [])].length > 0;
  const hasStopped = isStop && !isWaitingOnItsOwnWork;
  const step = isStop
    ? (hasStopped ? 'Stopped without resolving it' : 'Waiting on its background work')
    : stepOf(event.tool_name, event.tool_input);
  const activity = isStop ? undefined : activityOf(event.tool_name, event.tool_input);
  const [all, modelCalls] = await Promise.all([itsFeedback(), modelCallsOf(event.transcript_path)]);
  const reported = await Promise.all(all.filter(isWorkingOn).map(async (feedback) => (await report(feedback.id, 'progress', {
    step: step.slice(0, maxStepLength),
    ...said,
    ...await landingOf(feedback),
    // What it was given while at work, or went on with after a review, counts from
    // then on, as its time does.
    tokens: tokensOf(modelCalls, feedback.id === startedFor && !(feedback.supersededSessions ?? []).includes(feedback.claudeSession) ? undefined : Date.parse(feedback.sessionStartedAt)),
    ...(activity ? { activity } : {}),
    hasStopped,
  })).json()));
  if (isStop && reply) await reportMessage({ from: 'claude', text: reply });
  const mine = new Set(all.filter(isWorkingOn).map(({ id }) => id));
  const joined = mine.size > 0
    ? (await (await request('GET', '/feedback?status=open')).json()).feedback.filter(({ joint }) => mine.has(joint?.withId))
    : [];
  const followedUp = [...reported, ...joined].filter((feedback) => unreadFollowUps(feedback).length > 0).map(({ id }) => id);
  const newlyJoined = joined.filter(({ joint }) => joint.isUnread).map(({ id }) => id);
  const given = all.filter((feedback) => isIts(feedback) && feedback.isNewToSession).map(({ id }) => id);
  const notice = [
    ...(followedUp.length > 0 ? [`${tellOfFollowUp} It is on: ${followedUp.join(', ')}`] : []),
    ...(given.length > 0 ? [`${tellOfNewFeedback} Feedback id: ${given.join(', ')}`] : []),
    ...(newlyJoined.length > 0 ? [`${tellOfJoined} Feedback id: ${newlyJoined.join(', ')}`] : []),
  ].join('\n\n');
  if (!notice) return;
  if (!isStop) {
    console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: event.hook_event_name, additionalContext: notice } }));
  } else if (!event.stop_hook_active) {
    // Exit code 2 wakes the idle session and shows it this. Once: a session that
    // stops again without reading leaves what is new to another one.
    process.stderr.write(notice);
    process.exitCode = 2;
  }
}

/**
 * Sends the diff of the copy for each item that has not had it as it now is, so
 * the app can say how big it is while the session is still at work.
 */
async function sendChangesSoFar(items, { fingerprint }) {
  if (!fingerprint) return;
  await Promise.all(items.map(async ({ id, startedAt, changes }) => {
    // Kept in the copy: the fingerprint of what was last sent for the item.
    const sentFile = join(copyFolderOf(id), `.sent_changes_${id.slice(0, 8)}`);
    if (!startedAt || await readFile(sentFile, 'utf8').catch(() => undefined) === fingerprint) return;
    const earlier = changes ? (await (await request('GET', `/feedback/${id}/changes`)).json()).commits : [];
    await report(id, 'changes', { changesSoFar: await askCopies('changes-so-far', id, startedAt, JSON.stringify(earlier)) });
    await writeFile(sentFile, fingerprint);
  }));
}

/** After a tool call: what it changed, and whether that is on main. */
async function reportOutcome() {
  const { tool_name: tool, tool_input: input } = event;
  if (!['Edit', 'Write', 'NotebookEdit', 'Bash'].includes(tool)) return;
  const id = await itemWithCopy();
  const changes = id ? await askCopies('unlanded', id) : {};
  // Items that share a session share its copy, and so whether it has landed.
  const items = (await itsFeedback()).filter(isWorkingOn);
  await Promise.all(items.map(async (feedback) => report(feedback.id, 'progress', {
    step: stepOf(tool, input).slice(0, maxStepLength),
    ...changes,
    ...await landingOf(feedback),
  })));
  await sendChangesSoFar(items, changes);
}

// What is reported is only for show: an unreachable service must not disturb the
// session. A follow-up it could not be told of holds up its resolve_feedback.
const isAnswer = event.hook_event_name === 'UserPromptSubmit'
  || (event.hook_event_name === 'PostToolUse' && event.tool_name === 'AskUserQuestion');
const isOutcome = ['PostToolUse', 'PostToolUseFailure'].includes(event.hook_event_name);
await (isAnswer ? reportSaid() : isOutcome ? reportOutcome() : reportProgress()).catch(() => {});
