// How far the running release train's checks are, in `.release_train/progress`:
// by check, `<check>.json` with when it started and ended, and
// `<check>.tests.jsonl` with its test files (agent_work/test_progress_log.mjs).
// The times of node test files are kept for 7 days in ~/.claude/test-times/node,
// in the shape of the timing script's runs, which covers Flutter's.
import { mkdir, readdir, readFile, rm, stat, writeFile } from 'node:fs/promises';
import { homedir, loadavg } from 'node:os';
import { join } from 'node:path';

const keptFor = 7 * 24 * 60 * 60 * 1000;

export const testTimesFolder = () => join(homedir(), '.claude', 'test-times');

export class TrainProgressFolder {
  constructor(trainFolder, { timesFolder = join(testTimesFolder(), 'node') } = {}) {
    this.folder = join(trainFolder, 'progress');
    this.timesFolder = timesFolder;
  }

  #name = ({ kind, folder }) => `${kind} ${folder}`.replace(/\W+/g, '_');
  #checkFile = (check) => join(this.folder, `${this.#name(check)}.json`);
  #testsFile = (check) => join(this.folder, `${this.#name(check)}.tests.jsonl`);

  clear = () => rm(this.folder, { recursive: true, force: true });

  /** Notes the check as running and returns where its test files say how far they are. */
  async start(check) {
    await mkdir(this.folder, { recursive: true });
    await rm(this.#testsFile(check), { force: true });
    await writeFile(this.#checkFile(check), JSON.stringify({ startedAt: Date.now() }));
    return this.#testsFile(check);
  }

  async end(check, passed) {
    const { run, tests } = await this.read(check);
    await writeFile(this.#checkFile(check), JSON.stringify({ ...run, endedAt: Date.now(), passed }));
    if (check.kind === 'node') await this.#keepTimes(check, tests);
  }

  /** For a check that failed here and has passed since, without a shown run. */
  async notePassed(check) {
    const { run } = await this.read(check);
    if (run?.passed === false) await writeFile(this.#checkFile(check), JSON.stringify({ ...run, passed: true }));
  }

  /** `{ run, tests }`: `run` is null before the check starts; `tests` by file. */
  async read(check) {
    const text = (path) => readFile(path, 'utf8').catch(() => '');
    const run = await text(this.#checkFile(check));
    // The last line may be half written.
    const lines = (await text(this.#testsFile(check))).split('\n').slice(0, -1);
    return {
      run: run ? JSON.parse(run) : null,
      tests: new Map(lines.map((line) => JSON.parse(line)).map((test) => [test.file, test])),
    };
  }

  async #keepTimes({ folder }, tests) {
    const files = [...tests.values()].filter(({ state }) => state === 'passed').map(({ file, ms }) => ({ file, ms }));
    if (files.length === 0) return;
    await mkdir(this.timesFolder, { recursive: true });
    await writeFile(join(this.timesFolder, `${Date.now()}-${process.pid}.json`),
      JSON.stringify({ project: folder, endedAt: Date.now(), load: loadavg()[0], files }));
    for (const name of await readdir(this.timesFolder)) {
      const path = join(this.timesFolder, name);
      if (Date.now() - (await stat(path)).mtimeMs > keptFor) await rm(path, { force: true });
    }
  }
}
