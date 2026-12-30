#!/usr/bin/env node
// Claude Code hook for a session that handles feedback: tells the
// service what the session is doing and what the user and it say to each other,
// so the app can show both, and tells the session when the user adds a
// follow-up or when it is given more feedback. start_sessions.mjs registers it for that session only:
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
import { existsSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { basename, join } from 'node:path';
import { text } from 'node:stream/consumers';
import { unreadFollowUps } from './conversation.mjs';
import { feedbackClient, requireEnv } from './feedback_client.mjs';
import { FeedbackCopies } from './mac/feedback_copies/feedback_copy.mjs';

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

// Where a program's name is the command being run, not an argument to another.
const commandStart = String.raw`(?:^|[;&|({]|\b(?:then|do)\b)[ \t]*(?:(?:\w+=\S*|env|time|nohup|timeout \S+)\s+)*`;
const commandMatching = (program) => new RegExp(commandStart + program, 'm');
const landingCommand = commandMatching(String.raw`(?:(?:bash|sh|zsh)\s+)?\S*feedback-copy\.sh\s+land(?![\w-])`);
const serverDeployCommand = commandMatching(String.raw`(?:(?:bash|sh|zsh)\s+)?\S*\binfra/deploy\.sh\b[^;&|\n]*--up`);
const deployResultCommand = commandMatching(String.raw`\S*workbench\s+(?:deploy|job)(?![\w-])`);
const deployTools = ['mcp__workbench__deploy', 'mcp__workbench__job'];
const shippingCommand = commandMatching(
  String.raw`(?:git(?:\s+-[Cc]\s+\S+)*\s+(?:commit|push)(?![\w-])|\S*workbench\s+deploy(?![\w-])|(?:(?:bash|sh|zsh)\s+)?\S*\b(?:deploy\.sh\b|feedback-copy\.sh\s+land\b))`,
);
const testCommand = commandMatching(String.raw`(?:\S*flutter\s+test|node\s+--test)(?![\w-])`);
/** Programs that only look, so a command of nothing but these is reading. */
const readingProgram = /^(?:cd|ls|cat|head|tail|wc|rg|grep|find|sed -n|sort|uniq|echo|pwd|git(?: -C \S+)? (?:log|diff|status|show))(?![\w-])/;

/** `script` without heredoc bodies, quoted text and comments, which only mention programs. */
const commandsIn = (script) => script
  .replace(/<<-?\s*(['"]?)(\w+)\1(.*)\n[\s\S]*?\n\s*\2(?=\s|$)/g, '$3')
  .replace(/'[^']*'|"(?:\\.|[^"\\])*"|(?<![^\s;])#.*/g, 'Q');

/** Memory notes and scratch files are written at any point, and fix nothing. */
const isSessionFile = (path) =>
  path.startsWith(`${homedir()}/.claude/`) || /^\/(private\/)?(tmp|var\/folders)\//.test(path);

/** What a tool call spends its time on, or undefined when that is nothing to tell. */
function activityOf(tool, input) {
  if (['Edit', 'Write', 'NotebookEdit'].includes(tool)) {
    return isSessionFile(input.file_path ?? input.notebook_path) ? undefined : 'changing';
  }
  if (tool === 'mcp__workbench__deploy') return 'shipping';
  if (['Read', 'Grep', 'Glob', 'WebSearch', 'WebFetch'].includes(tool)) return 'reading';
  if (tool !== 'Bash') return undefined;
  const commands = commandsIn(input.command);
  if (shippingCommand.test(commands)) return 'shipping';
  const programs = commands.split(/[;&|\n]+/).map((part) => part.trim()).filter(Boolean);
  return programs.every((program) => readingProgram.test(program)) ? 'reading' : 'running';
}

/** The test run a command's output shows, or undefined when it shows none. */
function testRunOf(command, output) {
  if (!testCommand.test(commandsIn(command))) return undefined;
  const hasFailed = /Some tests failed|^(?:#|ℹ) fail [1-9]/m.test(output);
  const hasPassed = /All tests passed!|^(?:#|ℹ) fail 0$/m.test(output);
  // A filter may have cut the verdict off; then nothing is proven either way.
  if (!hasFailed && !hasPassed) return undefined;
  const count = output.match(/^(?:#|ℹ) pass (\d+)/m)?.[1] ?? output.match(/\+(\d+)(?: ~\d+)?: All tests passed!/)?.[1];
  return {
    passed: !hasFailed,
    command: command.match(/flutter\s+test|node\s+--test/)[0],
    ...(hasPassed && !hasFailed && count ? { count: Number(count) } : {}),
  };
}

/** Whether the command's output is piped on, which hides whether it succeeded. */
const isPiped = (commands, program) =>
  new RegExp(program.source + String.raw`[^\n;]*(?<!\|)\|(?!\|)`, program.flags).test(commands);

/**
 * The installs `output` of a deploy shows to have finished, whatever the call
 * asked for: a job names its app and platform when queued or looked up, and
 * only its own `succeeded` line proves it.
 */
function installsShownBy(output) {
  const jobs = new Map([...output.matchAll(/^(\S+)\t(\S+)\t(ios|macos)\t\w+$/gm)]
    .map(([, jobId, apps, platform]) => [jobId, { apps, onPhone: platform === 'ios' }]));
  const succeededIds = output.matchAll(/^(\S+)\t(?:\S+\t(?:ios|macos)\t)?succeeded$/gm);
  return [...new Set([...succeededIds].map(([, jobId]) => jobId))].flatMap((jobId) => jobs.get(jobId) ?? []);
}

/**
 * What a finished tool call proves, given whether the session's copy still holds
 * anything main does not. A command that failed proves only that.
 */
function evidenceOf(tool, input, response, { hasFailed, hasUnlanded }) {
  const output = typeof response === 'string'
    ? response
    : response?.stdout !== undefined
      ? `${response.stdout}\n${response.stderr ?? ''}`
      : [response?.content ?? response ?? []].flat().map((block) => block.text ?? '').join('\n');
  const commands = tool === 'Bash' ? commandsIn(input.command) : '';
  // One job of several may fail the call, and the others still be installed.
  const installs = deployTools.includes(tool) || deployResultCommand.test(commands) ? installsShownBy(output) : [];
  const shown = installs.length > 0 ? { installs } : {};
  if (tool !== 'Bash') return shown;
  const testRun = testRunOf(input.command, output);
  if (hasFailed) return testRun ? { ...shown, testRun: { ...testRun, passed: false } } : shown;
  const succeeded = (program) => program.test(commands) && !isPiped(commands, program);
  return {
    ...shown,
    ...(testRun ? { testRun } : {}),
    // git says whether it landed, so a refused landing cannot read as one.
    ...(landingCommand.test(commands) && !hasUnlanded ? { hasLanded: true } : {}),
    ...(succeeded(serverDeployCommand) ? { hasDeployedServer: true } : {}),
  };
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

/** What the session's copy holds that main does not; nothing when it has no copy. */
async function copyChanges() {
  const codeRoot = process.env.FEEDBACK_CODE_ROOT;
  if (!codeRoot) return {};
  const copies = new FeedbackCopies(codeRoot);
  // Any will do: they share the copy. An item resolved a while ago has left it.
  const id = (await itsFeedback()).map((feedback) => feedback.id).find((each) => existsSync(join(copies.folderOf(each), '.complete')));
  return id ? copies.changes(id) : {};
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
    || typed.includes(tellOfFollowUp) || typed.includes(tellOfNewFeedback);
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
  const all = await itsFeedback();
  const reported = await Promise.all(all.filter(isWorkingOn).map(async ({ id }) => (await report(id, 'progress', {
    step: step.slice(0, maxStepLength),
    ...said,
    ...(activity ? { activity } : {}),
    hasStopped,
  })).json()));
  if (isStop && reply) await reportMessage({ from: 'claude', text: reply });
  const followedUp = reported.filter((feedback) => unreadFollowUps(feedback).length > 0).map(({ id }) => id);
  const given = all.filter((feedback) => isIts(feedback) && feedback.isNewToSession).map(({ id }) => id);
  const notice = [
    ...(followedUp.length > 0 ? [`${tellOfFollowUp} It is on: ${followedUp.join(', ')}`] : []),
    ...(given.length > 0 ? [`${tellOfNewFeedback} Feedback id: ${given.join(', ')}`] : []),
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

/** After a tool call: what it changed and what it proved. */
async function reportOutcome() {
  const { tool_name: tool, tool_input: input, tool_response: response } = event;
  if (!['Edit', 'Write', 'NotebookEdit', 'Bash', ...deployTools].includes(tool)) return;
  const hasFailed = event.hook_event_name === 'PostToolUseFailure';
  const changes = await copyChanges();
  const evidence = evidenceOf(tool, input, hasFailed ? event.error : response,
    { hasFailed, hasUnlanded: changes.files?.length > 0 });
  // Items that share a session share its copy, and so what is proven about it.
  await Promise.all((await itsFeedback()).filter(isWorkingOn).map(({ id }) => report(id, 'progress', {
    step: stepOf(tool, input).slice(0, maxStepLength),
    ...changes,
    ...evidence,
  })));
}

// What is reported is only for show: an unreachable service must not disturb the
// session. A follow-up it could not be told of holds up its resolve_feedback.
const isAnswer = event.hook_event_name === 'UserPromptSubmit'
  || (event.hook_event_name === 'PostToolUse' && event.tool_name === 'AskUserQuestion');
const isOutcome = ['PostToolUse', 'PostToolUseFailure'].includes(event.hook_event_name);
await (isAnswer ? reportSaid() : isOutcome ? reportOutcome() : reportProgress()).catch(() => {});
