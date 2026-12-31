// How far along each test file of a run is, as lines appended while it goes:
//   {"file": "test/shelf_test.dart", "state": "running", "startedAt": ms}
//   {"file": "test/shelf_test.dart", "state": "passed", "startedAt": ms, "ms": 900}
// The last line of a file is how it stands, so that a rerun only adds lines.
// node_progress_reporter.mjs writes the same for `node --test`.
import { appendFile } from 'node:fs/promises';

export class TestProgressLog {
  #path;

  /** By file, the state last written for the run that began at `runStartedAt`. */
  #written = new Map();

  constructor(path) {
    this.#path = path;
  }

  /** Appends the files whose state changed; `progress` is `readTestReport`'s. */
  async note(progress, { runStartedAt }) {
    const changed = [...progress].filter(([file, { state }]) => this.#written.get(file) !== `${runStartedAt} ${state}`);
    for (const [file, { state }] of changed) this.#written.set(file, `${runStartedAt} ${state}`);
    if (changed.length === 0) return;
    await appendFile(this.#path, changed.map(([file, { state, startedMs, ms }]) => (
      `${JSON.stringify({ file, state, startedAt: runStartedAt + startedMs, ms })}\n`)).join(''));
  }
}
