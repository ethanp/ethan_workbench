import { readFile, rename, writeFile } from 'node:fs/promises';

/**
 * The feedback a pass began to start a session for and the service may not have
 * heard of: when each was begun, in ms, by feedback id, kept in the file at
 * `path`. Not safe for two passes at once.
 */
export class UnreportedStarts {
  constructor(path) {
    this.path = path;
  }

  async begunAt(id) {
    return (await this.#all())[id];
  }

  async begin(id) {
    await this.#save({ ...await this.#all(), [id]: Date.now() });
  }

  async forget(ids) {
    const all = await this.#all();
    if (!ids.some((id) => id in all)) return;
    await this.#save(Object.fromEntries(Object.entries(all).filter(([id]) => !ids.includes(id))));
  }

  async #all() {
    return JSON.parse(await readFile(this.path, 'utf8').catch(() => '{}'));
  }

  /** Renamed into place, so a pass killed here leaves the file whole. */
  async #save(starts) {
    await writeFile(`${this.path}.next`, JSON.stringify(starts));
    await rename(`${this.path}.next`, this.path);
  }
}
