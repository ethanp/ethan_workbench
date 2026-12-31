// What a session working on feedback has shown so far: its own plan, what it
// said and did and when, the tokens it used, and what is proven about its changes. Built up one
// report at a time; nothing here guesses how far along the session is.

/** `waiting` is for the user: a dialog it has open. */
export const activities = ['reading', 'changing', 'running', 'shipping', 'waiting'];

const maxDiaryEntries = 60;
const maxSpans = 300;

/** The feedback service's files that its container holds, as its Dockerfile copies them. */
export const serverFiles = [
  'package.json', 'server.mjs', 'feedback_store.mjs', 'feedback_status.mjs', 'design_first.mjs', 'route_question.mjs', 'conversation.mjs',
  'question_board.mjs', 'session_progress.mjs',
];

/** A change to one of these is live only once the server is deployed. */
const isServerPath = (path) => path.startsWith('infra/')
  || serverFiles.some((file) => path === `Flutter/workbench/feedback_service/${file}`)
  || path === 'Flutter/workbench/feedback_service/Dockerfile';

/** Changes under these reach the phone only when the app is installed on it again. */
const appPath = /^Flutter\/[^/]+\/((lib|ios|assets)\/|pubspec\.yaml$)/;

/**
 * `progress` after `report`, made at `now`. What a report leaves out stays as
 * it was. `files` is everything the copy holds that main does not, so it is
 * empty both after landing and after taking a change back: only `hasLanded`
 * tells the two apart.
 */
export function progressAfter(progress, report, now) {
  const { step, note, saidAt = now, activity, files, fingerprint, testRun, hasLanded, landedInputs, hasDeployedServer, installs, tokens, isTesting } = report;
  const next = { ...progress, step, updatedAt: now, spans: progress?.spans ?? [], diary: progress?.diary ?? [] };

  // Each report counts from the start, so the latest replaces the one before.
  if (tokens) next.tokens = tokens;
  if (note && note !== next.note) {
    next.note = note;
    next.diary = [...next.diary, { at: saidAt, text: note }].slice(-maxDiaryEntries);
  }
  if (isTesting !== undefined) next.isTesting = isTesting;
  if (activity && next.spans.at(-1)?.activity !== activity) {
    next.spans = [...next.spans, { at: now, activity }].slice(-maxSpans);
  }
  // A command after which the files differ was changing them, whatever it looked
  // like. Without an earlier look at them there is nothing to differ from.
  const hasNewContent = files?.length > 0 && progress?.fingerprint !== undefined && fingerprint !== progress.fingerprint;
  if (hasNewContent && !hasLanded && ['reading', 'running'].includes(next.spans.at(-1)?.activity)) {
    next.spans = [...next.spans.slice(0, -1), { ...next.spans.at(-1), activity: 'changing' }];
  }
  if (files && fingerprint !== next.fingerprint && !hasLanded && !next.landedAt) {
    next.files = files;
    next.fingerprint = fingerprint;
    if (files.length > 0) next.filesChangedAt = now;
  } else if (files?.length > 0 && next.landedAt && fingerprint !== next.fingerprint) {
    // More work after landing: what was on main and installed is no longer all of it.
    Object.assign(next, { files, fingerprint, filesChangedAt: now, landedAt: undefined, landedInputs: undefined, serverDeployedAt: undefined, installs: undefined });
  }
  if (testRun) {
    next.tests = { ...testRun, at: now, fingerprint: next.fingerprint };
  }
  if (hasLanded) {
    next.landedAt ??= now;
    if (landedInputs) next.landedInputs = landedInputs;
  }
  if (hasDeployedServer) next.serverDeployedAt = now;
  if (installs) next.installs = [...next.installs ?? [], ...installs.map((install) => ({ at: now, ...install }))];
  return next;
}

/**
 * The steps Claude wrote, of which the first `done` are done. A step keeps the
 * time it was first done, by its title.
 */
export function planAfter(plan = [], { steps, done }, now) {
  const doneAt = new Map(plan.map((step) => [step.title, step.doneAt]));
  return steps.map((title, index) => (index < done ? { title, doneAt: doneAt.get(title) ?? now } : { title }));
}

/** Progress as it is served, with what follows from the files worked out. */
export function servedProgress(progress, stoppedAt) {
  if (!progress) return undefined;
  const { fingerprint, files = [], spans = [], diary = [], plan = [], installs = [], tests, ...shown } = progress;
  return {
    ...shown,
    stoppedAt,
    files,
    spans,
    diary,
    plan,
    installs,
    tests: tests && {
      passed: tests.passed,
      command: tests.command,
      count: tests.count,
      at: tests.at,
      isSinceLastChange: tests.fingerprint === fingerprint,
    },
    needsServerDeploy: files.some(isServerPath),
    needsPhoneInstall: files.some((path) => appPath.test(path)),
  };
}
