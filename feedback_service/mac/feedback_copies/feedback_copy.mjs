#!/usr/bin/env node
// Gives each feedback session a copy of the code to itself, so its unfinished
// work never sits in the checkouts under Active/, and brings it back once it
// may ship. A copy is `.feedback_copies/<first 8 of the feedback's id>/` with a
// git worktree of every repo but agent-rules, laid out as under Active/ so that
// paths between repos hold. Worktrees are detached: no branch is ever made.
//
// Feedback that one session handles together shares a copy. It is named after all
// of them, `<8>_<8>.../`, and `.feedback_copies/<8>` is then a link to it.
//
//   feedback_copy.mjs make <id>...         prints the folder of the copy they share; keeps one there is
//   feedback_copy.mjs check <id>           fails when the copy holds work that has not landed
//   feedback_copy.mjs land <id>            brings its commits to each repo's main, and pushes them
//   feedback_copy.mjs prune <id to keep>...   removes every other copy
//
// Takes FEEDBACK_CODE_ROOT, the Active/ folder.
import { execFile } from 'node:child_process';
import { createHash } from 'node:crypto';
import { constants, existsSync } from 'node:fs';
import { cp, lstat, mkdir, readdir, readFile, realpath, rename, rm, symlink, unlink, writeFile } from 'node:fs/promises';
import { basename, dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

const run = promisify(execFile);

/** Something the session has to deal with, said so that it can. */
export class CannotLand extends Error {}

/**
 * What git ignores and a checkout still needs to run its tests. The rest is
 * builds and editor files.
 */
const isNeededThoughIgnored = (path) =>
  /^(.*\.env|\.real_data|\.dart_tool|pubspec\.lock|.*\.(g|freezed)\.dart)$/.test(basename(path))
  || (path.split('/').includes('assets') && basename(path) !== '.DS_Store');

/**
 * Its hooks point every agent's rules and skills at the checkout they run in, so
 * a copy of it would take over the live ones. It is edited in place.
 */
const withoutCopy = 'agent-rules';

/**
 * Git run in one checkout; resolves to what it printed. Hooks stay off: they are
 * written for the checkouts under Active/ and may act on more than the repo.
 */
const gitIn = (folder) => async (...args) =>
  (await run('git', ['-C', folder, '--no-optional-locks', '-c', 'core.hooksPath=/dev/null', ...args], { maxBuffer: 256 * 1024 * 1024 })).stdout.trimEnd();

/** Ends the name of a copy whose removal has begun. */
const halfRemoved = '.removing';

const isIdName = (name) => /^[0-9a-f]{8}$/.test(name);
const isSharedName = (name) => /^[0-9a-f]{8}(_[0-9a-f]{8})+$/.test(name);

/** In a copy made for an item that left a shared one: a link to that one. */
const earlierCopy = 'earlier_copy';

export class FeedbackCopies {
  constructor(codeRoot) {
    this.codeRoot = codeRoot;
    this.root = join(codeRoot, '.feedback_copies');
  }

  folderOf(id) {
    if (!/^[0-9a-f]{8}(-|$)/.test(id)) throw new Error(`Not a feedback id: ${id}`);
    return join(this.root, id.slice(0, 8));
  }

  /** Every repo that is copied, by its path under the code root. */
  async repos() {
    const under = async (folder) => (await readdir(join(this.codeRoot, folder), { withFileTypes: true }))
      .filter((entry) => entry.isDirectory()).map(({ name }) => join(folder, name));
    return [...await under('.'), ...await under('Flutter')]
      .filter((path) => path !== withoutCopy && existsSync(join(this.codeRoot, path, '.git')));
  }

  /** The ids, cut to 8, whose feedback works in the shared copy `name`. */
  async #sharersOf(name) {
    const sharers = [];
    for (const entry of await readdir(this.root, { withFileTypes: true })) {
      if (!isIdName(entry.name) || !entry.isSymbolicLink()) continue;
      if (await this.#sharedBy(entry.name) === name) sharers.push(entry.name);
    }
    return sharers;
  }

  /** The name of the shared copy that `idName` links to, or null. */
  async #sharedBy(idName) {
    const path = join(this.root, idName);
    if (!(await lstat(path).catch(() => null))?.isSymbolicLink()) return null;
    return basename(await realpath(path).catch(() => ''));
  }

  /**
   * One copy for all of `ids`, which one session handles; resolves to its folder.
   * Another round of the same feedback goes on with what is there, unless others
   * share that: their session may still work in it.
   */
  async make(...ids) {
    const names = ids.map((id) => basename(this.folderOf(id)));
    const shared = await this.#sharedBy(names[0]);
    if (shared && (await this.#sharersOf(shared)).every((name) => names.includes(name))) {
      await this.#share(shared, names);
      return join(this.root, shared);
    }
    if (names.length > 1) {
      const together = names.join('_');
      await this.#makeCopy(join(this.root, together));
      await this.#share(together, names);
      return join(this.root, together);
    }
    const folder = join(this.root, names[0]);
    if (shared) await unlink(folder);
    await this.#makeCopy(folder);
    if (shared) await symlink(join('..', shared), join(folder, earlierCopy));
    return folder;
  }

  /** Has each of `names` work in the shared copy `together`. */
  async #share(together, names) {
    for (const name of names) {
      if (await this.#sharedBy(name) === together) continue;
      await this.#leave(name);
      await symlink(together, join(this.root, name));
    }
  }

  /** Removes the item's own copy, or its link to a shared one. */
  async #leave(name) {
    const path = join(this.root, name);
    const entry = await lstat(path).catch(() => null);
    if (entry?.isSymbolicLink()) await unlink(path);
    else if (entry) await this.#removeKeepingWork(name);
  }

  /** From what is committed: another session's unfinished edits stay out. */
  async #makeCopy(folder) {
    if (existsSync(join(folder, '.complete'))) return;
    await this.#remove(folder);
    for (const path of await this.repos()) {
      const original = join(this.codeRoot, path);
      const copy = join(folder, path);
      await mkdir(dirname(copy), { recursive: true });
      const git = gitIn(original);
      await git('worktree', 'prune');
      await git('worktree', 'add', '--detach', '--quiet', copy, 'HEAD');
      const ignored = (await git('ls-files', '-z', '--others', '--ignored', '--exclude-standard', '--directory')).split('\0');
      for (const file of ignored.filter((file) => file && isNeededThoughIgnored(file))) {
        // A copy-on-write clone where the disk can, so it takes no space.
        await cp(join(original, file), join(copy, file), { recursive: true, mode: constants.COPYFILE_FICLONE, verbatimSymlinks: true });
        if (basename(file) === '.dart_tool') await rm(join(copy, file, 'flutter_build'), { recursive: true, force: true });
      }
    }
    if (existsSync(join(this.codeRoot, '.mcp.json'))) await cp(join(this.codeRoot, '.mcp.json'), join(folder, '.mcp.json'));
    await writeFile(join(folder, '.complete'), '');
  }

  /** What the copy holds that its repos' main branches do not. */
  async #unlanded(folder) {
    // At once: a session's every edit and command asks.
    const found = await Promise.all((await this.repos()).map(async (path) => {
      const copy = join(folder, path);
      if (!existsSync(join(copy, '.git'))) return undefined;
      const git = gitIn(copy);
      const changes = await git('status', '--porcelain');
      const main = await gitIn(join(this.codeRoot, path))('rev-parse', 'HEAD');
      const commits = Number(await git('rev-list', '--count', `${main}..HEAD`));
      return changes || commits ? { path, copy, original: join(this.codeRoot, path), git, changes, commits, main } : undefined;
    }));
    return found.filter(Boolean);
  }

  /**
   * The files the copy holds that main does not, by their path under the code
   * root, and a fingerprint of what is in them that a commit leaves unchanged.
   */
  async changes(id) {
    const folder = this.folderOf(id);
    const files = [];
    const fingerprint = createHash('sha256');
    for (const { path, copy, git, main } of await this.#unlanded(folder)) {
      const named = async (...args) => (await git(...args)).split('\0').filter(Boolean);
      const changed = new Set([
        ...await named('diff', '--name-only', '-z', `${main}...HEAD`),
        ...await named('diff', '--name-only', '-z', 'HEAD'),
        ...await named('ls-files', '-z', '--others', '--exclude-standard'),
      ]);
      for (const file of [...changed].sort()) {
        files.push(join(path, file));
        // A deleted file reads as empty.
        fingerprint.update(`${path}/${file}\0`).update(await readFile(join(copy, file)).catch(() => ''));
      }
    }
    return { files, fingerprint: fingerprint.digest('hex') };
  }

  async check(id) {
    const unlanded = await this.#unlanded(this.folderOf(id));
    if (unlanded.length === 0) return;
    throw new CannotLand([
      'This feedback has work that is not on main yet:',
      ...unlanded.map(({ path, commits, changes }) => `  ${path}: ${[commits && `${commits} commits`, changes && 'uncommitted changes'].filter(Boolean).join(', ')}`),
      'Commit it in the copy and land it first.',
    ].join('\n'));
  }

  /**
   * All repos or none: each is checked before any main moves. Resolves to the
   * paths that landed. Rejects with CannotLand, having moved no main, when a
   * step is the session's to take first.
   */
  async land(id) {
    if (!existsSync(join(this.folderOf(id), '.complete'))) throw new CannotLand(`There is no copy of the code for ${id}.`);
    const unlanded = await this.#unlanded(this.folderOf(id));
    const uncommitted = unlanded.filter(({ changes }) => changes);
    if (uncommitted.length > 0) {
      throw new CannotLand(`Commit these in the copy first: ${uncommitted.map(({ copy }) => copy).join(', ')}`);
    }
    const rebased = [];
    for (const { path, copy, git, main } of unlanded) {
      if (await git('merge-base', 'HEAD', main) === main) continue;
      try {
        await git('rebase', '--quiet', main);
      } catch {
        throw new CannotLand(`main has changed the same lines as you in ${path}. A rebase is under way in ${copy}: ` +
          'resolve it there (git add, then GIT_EDITOR=true git rebase --continue), check the result, and land again.');
      }
      rebased.push(path);
    }
    if (rebased.length > 0) {
      throw new CannotLand(`main had moved on in ${rebased.join(', ')}. Your commits now sit on top of it. ` +
        'Run the checks again in the copy, since the combination is new, and then land again.');
    }
    for (const { path, original, git, main } of unlanded) {
      const inOriginal = gitIn(original);
      const branch = await inOriginal('branch', '--show-current');
      if (!['main', 'master'].includes(branch)) throw new CannotLand(`${original} is not on its main branch, so nothing can land there.`);
      const mine = new Set((await git('diff', '--name-only', '-z', main, 'HEAD')).split('\0').filter(Boolean));
      const pending = (await inOriginal('status', '--porcelain', '-z', '--no-renames', '--untracked-files=all'))
        .split('\0').filter(Boolean).map((line) => line.slice(3));
      const inTheWay = pending.filter((file) => mine.has(file));
      if (inTheWay.length > 0) {
        throw new CannotLand(`${original} has unfinished edits by someone else in files you changed: ${inTheWay.join(', ')}. ` +
          `Commit the pending work of ${path} there, after checking it for secrets, and land again.`);
      }
    }
    for (const { original, git } of unlanded) {
      await gitIn(original)('merge', '--ff-only', '--quiet', await git('rev-parse', 'HEAD'));
    }
    for (const { path, original } of unlanded) {
      const inOriginal = gitIn(original);
      if (!await inOriginal('remote')) continue;
      await inOriginal('push', '--quiet').catch((error) => {
        throw new CannotLand(`${path} is on main here but was not pushed. Push it from ${original}. Git said: ${error.stderr?.trim()}`);
      });
    }
    return unlanded.map(({ path }) => path);
  }

  /** A shared copy stays while any of its items does. Resolves to the names of the copies it removed. */
  async prune(idsToKeep) {
    for (const leftover of existsSync(this.root) ? await readdir(this.root) : []) {
      if (leftover.endsWith(halfRemoved)) await this.#delete(join(this.root, leftover));
    }
    const kept = new Set(idsToKeep.map((id) => basename(this.folderOf(id))));
    const entries = existsSync(this.root) ? await readdir(this.root, { withFileTypes: true }) : [];
    const removed = [];
    for (const entry of entries.filter(({ name }) => isIdName(name) && !kept.has(name))) {
      await this.#leave(entry.name);
      if (!entry.isSymbolicLink()) removed.push(entry.name);
    }
    for (const { name } of entries.filter(({ name }) => isSharedName(name))) {
      if ((await this.#sharersOf(name)).length > 0) continue;
      await this.#removeKeepingWork(name);
      removed.push(name);
    }
    return removed;
  }

  async #removeKeepingWork(name) {
    const folder = join(this.root, name);
    await this.#saveUnlanded(folder, name);
    await this.#remove(folder);
  }

  /** A dropped design's code goes with its copy, but can still be had back. */
  async #saveUnlanded(folder, name) {
    for (const { path, git, main } of await this.#unlanded(folder)) {
      await git('add', '--all');
      const patch = await git('diff', '--cached', '--binary', await git('merge-base', 'HEAD', main));
      const removed = join(this.root, 'removed');
      await mkdir(removed, { recursive: true });
      await writeFile(join(removed, `${name}_${path.replaceAll('/', '_')}.patch`), `${patch}\n`);
    }
  }

  async #remove(folder) {
    if (!existsSync(folder)) return;
    // Out of the way in one step: a copy with half its files gone would read as
    // one whose session deleted them.
    await rename(folder, folder + halfRemoved);
    await this.#delete(folder + halfRemoved);
  }

  /** Something still writing to the folder can fail this; the next prune goes on. */
  async #delete(folder) {
    await rm(folder, { recursive: true, force: true, maxRetries: 3 });
    for (const path of await this.repos()) await gitIn(join(this.codeRoot, path))('worktree', 'prune');
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [verb, ...ids] = process.argv.slice(2);
  const copies = new FeedbackCopies(process.env.FEEDBACK_CODE_ROOT);
  try {
    if (verb === 'make') console.log(await copies.make(...ids));
    else if (verb === 'check') await copies.check(ids[0]);
    else if (verb === 'land') console.log(`On main: ${(await copies.land(ids[0])).join(', ') || 'nothing new'}`);
    else if (verb === 'prune') for (const name of await copies.prune(ids)) console.log(`Removed the copy of ${name}`);
    else throw new Error('Usage: feedback_copy.mjs make|check|land|prune <id>...');
  } catch (error) {
    console.error(error instanceof CannotLand ? error.message : error);
    process.exitCode = 1;
  }
}
