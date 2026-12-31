// What a session working on feedback has shown so far: its own plan, what it
// said and did and when, the tokens it used, and whether its changes are on main. Built up one
// report at a time; nothing here guesses how far along the session is.

/** `waiting` is for the user: a dialog it has open. */
export const activities = ['reading', 'changing', 'testing', 'running', 'shipping', 'waiting'];

const maxDiaryEntries = 60;
const maxSpans = 300;

/**
 * `progress` after `report`, made at `now`. What a report leaves out stays as
 * it was. `files` is everything the copy holds that main does not, so it is
 * empty both after landing and after taking a change back: only `hasLanded`
 * tells the two apart.
 */
export function progressAfter(progress, report, now) {
  const { step, note, saidAt = now, activity, files, fingerprint, hasLanded, landedInputs, tokens } = report;
  const next = { ...progress, step, updatedAt: now, spans: progress?.spans ?? [], diary: progress?.diary ?? [] };
  // A command reports when it begins and again when it ends, under the same
  // step, so the step's start outlasts the reports about it.
  if (step !== progress?.step) next.stepStartedAt = now;

  // Each report counts from the start, so the latest replaces the one before.
  if (tokens) next.tokens = tokens;
  if (note && note !== next.note) {
    next.note = note;
    next.diary = [...next.diary, { at: saidAt, text: note }].slice(-maxDiaryEntries);
  }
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
  } else if (files?.length > 0 && next.landedAt && fingerprint !== next.fingerprint) {
    // More work after landing: what was on main is no longer all of it.
    Object.assign(next, { files, fingerprint, landedAt: undefined, landedInputs: undefined });
  }
  if (hasLanded) {
    next.landedAt ??= now;
    if (landedInputs) next.landedInputs = landedInputs;
  }
  return next;
}

/**
 * The steps Claude wrote, each `{ title, item? }`, of which the first `done` are
 * done. `item` is the id of the one it serves, of those worked as one. A step
 * keeps the time it was first done, by its title.
 */
export function planAfter(plan = [], { steps, done }, now) {
  const doneAt = new Map(plan.map((step) => [step.title, step.doneAt]));
  return steps.map((step, index) => (index < done ? { ...step, doneAt: doneAt.get(step.title) ?? now } : step));
}

/** Progress as it is served, with what follows from the files worked out. */
export function servedProgress(progress, stoppedAt) {
  if (!progress) return undefined;
  const { fingerprint, files = [], spans = [], diary = [], plan = [], ...shown } = progress;
  return { ...shown, stoppedAt, files, spans, diary, plan };
}
