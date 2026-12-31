// Tests the release train saw both fail and pass on the same committed code, and
// the feedback that gets each one fixed: one open item per test, which gets a
// session of its own.
import { randomUUID } from 'node:crypto';
import { appendFile, mkdir, readFile, writeFile } from 'node:fs/promises';
import { availableParallelism, loadavg } from 'node:os';
import { join } from 'node:path';
import { describeFailures } from '../../../agent_work/test_failures.mjs';

/** How long a failure is kept for a later pass on the same code to show it flaky. */
const failureCountsForMs = 24 * 60 * 60 * 1000;

/** Leaves room for the rest of the message within what the service takes. */
const keptFailureLength = 8000;

const jsonLines = async (path) =>
  (await readFile(path, 'utf8').catch(() => '')).split('\n').filter(Boolean).map((line) => JSON.parse(line));

const asJsonLines = (entries) => entries.map((entry) => `${JSON.stringify(entry)}\n`).join('');

/**
 * `code` below names a check's kind, its package and the committed trees it
 * reads, so that equal values mean the same test of the same code.
 */
export class FlakyTests {
  /** `fileFeedback({ heading, app, message })` files it unless one so headed is open. */
  constructor(folder, { fileFeedback, log }) {
    Object.assign(this, { folder, fileFeedback, log });
  }

  #failuresFile = () => join(this.folder, 'failed_tests.jsonl');
  #unfiledFile = () => join(this.folder, 'unfiled_flaky_tests.jsonl');

  /**
   * `failures` are the run's failing tests, as test_failures.mjs reads them, and
   * `report` what it said, which stands for them when it names none.
   */
  async noteFailure(code, { label, failures, report }) {
    await mkdir(this.folder, { recursive: true });
    const failed = failures.length > 0
      ? failures.map((failure) => ({ name: failure.name, file: failure.file, said: describeFailures([failure]) }))
      : [{ said: report }];
    await appendFile(this.#failuresFile(), asJsonLines(failed.map((test) => ({
      ...test, said: test.said.slice(0, keptFailureLength), code, label, at: Date.now(), load: Math.round(loadavg()[0]),
    }))));
  }

  /**
   * A pass of `files`, or of the whole check when undefined. Whatever of it had
   * failed on this code is queued for `fileWaiting`.
   */
  async notePass(code, { folder, files }) {
    const flaky = new Map();
    for (const failure of await jsonLines(this.#failuresFile())) {
      if (failure.code !== code || Date.now() - failure.at >= failureCountsForMs) continue;
      // A failure in no known file is only answered by the whole check.
      if (files && !files.includes(failure.file)) continue;
      const heading = failure.name
        ? `Flaky test: ${failure.file ? join(folder, failure.file) : folder}: ${failure.name}`
        : `Flaky check: ${failure.label}`;
      flaky.set(heading, failure);
    }
    if (flaky.size === 0) return;
    const [, app] = folder.match(/^Flutter\/([^/]+)/) ?? [];
    this.log([...flaky.keys()].join('\n'));
    await appendFile(this.#unfiledFile(), asJsonLines([...flaky].map(([heading, { label, load, said }]) => ({
      heading,
      app: app ?? 'workbench',
      message: `${heading}\n\n` +
        `The release train saw it fail and then pass on the same committed code (${label}, ` +
        `load ${load} on ${availableParallelism()} cores). Find the cause and remove it. ` +
        'Do not add retries, skips or longer timeouts.\n\n' +
        `The failure:\n${said}`,
    }))));
  }

  /** Files what is queued. What the service does not take stays for the next train. */
  async fileWaiting() {
    const waiting = await jsonLines(this.#unfiledFile());
    if (waiting.length === 0) return;
    const unfiled = [];
    for (const report of waiting) {
      await this.fileFeedback(report).catch((error) => {
        this.log(`Could not file "${report.heading}", so the next train tries again: ${error.message}`);
        unfiled.push(report);
      });
    }
    await writeFile(this.#unfiledFile(), asJsonLines(unfiled));
    const recent = (await jsonLines(this.#failuresFile())).filter(({ at }) => Date.now() - at < failureCountsForMs);
    await writeFile(this.#failuresFile(), asJsonLines(recent));
  }
}

/** Files through the feedback service, called with a `feedbackClient` request. */
export const fileThroughFeedbackService = (request) => async ({ heading, app, message }) => {
  const { feedback } = await (await request('GET', '/feedback?status=open')).json();
  if (feedback.some((item) => item.message.startsWith(`${heading}\n`))) return;
  await request('PUT', `/feedback/${randomUUID()}`, {
    app, message, sentAt: new Date().toISOString(), platform: 'release train', ownSession: true,
  });
};
