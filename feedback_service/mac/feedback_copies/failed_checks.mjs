// What each check the release train saw fail said, kept to be read later: one
// file per failed run, with its failing tests and then its whole output. A check
// that passes on rerun leaves its file.
import { appendFile, mkdir, readdir, rm, stat, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { describeFailures } from '../../../agent_work/test_failures.mjs';

const keptForMs = 7 * 24 * 60 * 60 * 1000;

/** The end of an output longer than this is what is kept. */
const keptOutputLength = 5 * 1024 * 1024;

/** How much of a failure goes into the answer to a session; the file has all of it. */
const toldTests = 5;
const toldLines = 20;
const toldOutputLines = 30;

export class FailedChecks {
  #keptCount = 0;

  constructor(trainFolder) {
    this.folder = join(trainFolder, 'failed_checks');
  }

  /**
   * Writes the failed run and returns what to tell a session of it, ending in
   * the file's path. `aboard` names the copies on the train.
   */
  async keep(check, { failures = [], output = '' }, aboard) {
    await mkdir(this.folder, { recursive: true });
    await this.#forgetOld();
    const at = new Date().toISOString();
    const path = join(this.folder, `${at.replaceAll(':', '-')}-${process.pid}-${this.#keptCount++}.log`);
    await writeFile(path, [
      `${check.label}, failed ${at} on the train of ${aboard.join(', ')}`,
      ...(failures.length > 0 ? ['', 'Failing tests:', describeFailures(failures),
        ...failures.filter(({ printed }) => printed).flatMap(({ name, printed }) => ['', `Printed by ${name}:`, printed])] : []),
      '', 'Whole output:', output.slice(-keptOutputLength), '',
    ].join('\n'));
    const said = failures.length > 0
      ? describeFailures(failures, { mostTests: toldTests, mostLines: toldLines })
      : output.trim().split('\n').slice(-toldOutputLines).join('\n');
    return { path, report: `${said}\nAll of it: ${path}`.trim() };
  }

  async notePassedOnRerun(path) {
    await appendFile(path, '\nIt then passed on rerun with every item on.\n');
  }

  async #forgetOld() {
    for (const name of await readdir(this.folder)) {
      const path = join(this.folder, name);
      if (Date.now() - (await stat(path)).mtimeMs > keptForMs) await rm(path, { force: true });
    }
  }
}
