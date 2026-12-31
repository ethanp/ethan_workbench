#!/usr/bin/env node
// Gives each feedback session a copy of the code to itself, so its unfinished
// work never sits in the checkouts under Active/, and brings it back once it
// may ship. A copy is a folder in `.feedback_copies/` with a git worktree of
// every repo but agent-rules, laid out as under Active/ so that paths between
// repos hold. Worktrees are detached: no branch is ever made.
//
// Feedback finds its copy by the link `.feedback_copies/<first 8 of its id>`. Any
// number of items can link to one copy, since a session at work may be given more.
//
//   feedback_copy.mjs make <id>            prints the folder of its copy; keeps one there is
//   feedback_copy.mjs join <id> <other id> has it work in the copy that the other has
//   feedback_copy.mjs check <id>           fails when the copy holds work that has not landed
//
// release_train.mjs brings what is committed in a copy to main.
//   feedback_copy.mjs prune <id to keep>...   removes every other copy
//   feedback_copy.mjs changes <id> <since> [<earlier commits, as JSON>]
//                                           prints the combined diff of what was landed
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

/** What `build_runner` writes beside its source: `x.g.dart` beside `x.dart`. */
const generatedSuffix = /\.(g|freezed)\.dart$/;

/**
 * Its hooks point every agent's rules and skills at the checkout they run in, so
 * a copy of it would take over the live ones. It is edited in place.
 */
const withoutCopy = 'agent-rules';

/**
 * Git run in one checkout; resolves to what it printed. Hooks stay off: they are
 * written for the checkouts under Active/ and may act on more than the repo.
 */
export const gitIn = (folder, env) => async (...args) =>
  (await run('git', ['-C', folder, '--no-optional-locks', '-c', 'core.hooksPath=/dev/null', ...args], {
    maxBuffer: 256 * 1024 * 1024,
    env: { ...process.env, ...env },
  })).stdout.trimEnd();

/** In a copy: every run of commits it has put on a main, oldest first. */
const landedCommitsFile = '.landed_commits.json';

/** Committed by mistake or not, their contents are not sent anywhere. */
const secretFiles = ['.env', '.env.*', '*.env', '*.pem', '*.key', '*.p8', '*.p12', '*.mobileprovision']
  .map((name) => `:(exclude,glob)**/${name}`);

/** Ends the name of a copy whose removal has begun. */
const halfRemoved = '.removing';

/** The copy that release_train.mjs stacks and checks what it ships in. */
export const stagingId = '00000000';

const isIdName = (name) => /^[0-9a-f]{8}$/.test(name);
/** `copy_<the id it was made for>`, numbered when that one had a copy before. */
const isCopyName = (name) => /^copy_[0-9a-f]{8}(_\d+)?$/.test(name);

/** In a copy made for an item that left one others still use: a link to that one. */
const earlierCopy = 'earlier_copy';

export class FeedbackCopies {
  constructor(codeRoot, { flutter = '/opt/homebrew/share/flutter/bin/flutter' } = {}) {
    this.codeRoot = codeRoot;
    this.flutter = flutter;
    this.root = join(codeRoot, '.feedback_copies');
  }

  folderOf(id) {
    if (!/^[0-9a-f]{8}(-|$)/.test(id)) throw new Error(`Not a feedback id: ${id}`);
    return join(this.root, id.slice(0, 8));
  }

  /** The name of the copy that `id` works in. */
  async copyNameOf(id) {
    const name = await this.#copyOf(basename(this.folderOf(id)));
    if (!name || !existsSync(join(this.root, name, '.complete'))) throw new CannotLand(`There is no copy of the code for ${id}.`);
    return name;
  }

  /** Every repo that is copied, by its path under the code root. */
  async repos() {
    const under = async (folder) => (await readdir(join(this.codeRoot, folder), { withFileTypes: true }))
      .filter((entry) => entry.isDirectory()).map(({ name }) => join(folder, name));
    return [...await under('.'), ...await under('Flutter')]
      .filter((path) => path !== withoutCopy && existsSync(join(this.codeRoot, path, '.git')));
  }

  /** The ids, cut to 8, whose feedback works in the copy `name`. */
  async #sharersOf(name) {
    const sharers = [];
    for (const entry of await readdir(this.root, { withFileTypes: true })) {
      if (isIdName(entry.name) && await this.#copyOf(entry.name) === name) sharers.push(entry.name);
    }
    return sharers;
  }

  /** The name of the copy that `idName` links to, or null. */
  async #copyOf(idName) {
    const path = join(this.root, idName);
    if (!(await lstat(path).catch(() => null))?.isSymbolicLink()) return null;
    return basename(await realpath(path).catch(() => ''));
  }

  /**
   * Resolves to the folder of its copy. Another round of the same feedback goes
   * on with what is there, unless others share that: their session may still work
   * in it.
   */
  async make(id) {
    const name = basename(this.folderOf(id));
    const earlier = await this.#copyOf(name);
    if (earlier && (await this.#sharersOf(earlier)).length === 1) return join(this.root, earlier);
    // A copy that was not finished is made again; any other belongs to someone.
    let own = `copy_${name}`;
    for (let number = 2; existsSync(join(this.root, own, '.complete')); number += 1) own = `copy_${name}_${number}`;
    await this.#makeCopy(join(this.root, own));
    if (earlier) await symlink(join('..', earlier), join(this.root, own, earlierCopy));
    await this.#link(name, own);
    return join(this.root, own);
  }

  /** Has `id`, which no session has worked on yet, work in the copy that `other` has. */
  async join(id, other) {
    const copy = await this.#copyOf(basename(this.folderOf(other)));
    if (!copy || !existsSync(join(this.root, copy, '.complete'))) throw new Error(`${other} has no copy of the code to share.`);
    await this.#link(basename(this.folderOf(id)), copy);
  }

  async #link(name, copy) {
    await rm(join(this.root, name), { force: true });
    await symlink(copy, join(this.root, name));
  }

  /** From what is committed: another session's unfinished edits stay out. */
  async #makeCopy(folder) {
    await this.#remove(folder);
    for (const path of await this.repos()) {
      const original = join(this.codeRoot, path);
      const copy = join(folder, path);
      await mkdir(dirname(copy), { recursive: true });
      const git = gitIn(original);
      await git('worktree', 'prune');
      await git('worktree', 'add', '--detach', '--quiet', copy, 'HEAD');
      for (const file of await this.#neededThoughIgnored(original)) {
        // Its source may be new in the checkout and not committed.
        if (generatedSuffix.test(file) && !existsSync(join(copy, file.replace(generatedSuffix, '.dart')))) continue;
        await this.#clone(join(original, file), join(copy, file));
        if (basename(file) === '.dart_tool') await rm(join(copy, file, 'flutter_build'), { recursive: true, force: true });
      }
      await this.#regenerate(original, copy);
    }
    if (existsSync(join(this.codeRoot, '.mcp.json'))) await cp(join(this.codeRoot, '.mcp.json'), join(folder, '.mcp.json'));
    await writeFile(join(folder, '.complete'), '');
  }

  /**
   * Takes the checkout's `.env` files and real-data snapshots again, into a copy
   * that is used again. They change without a commit, as when a data migration
   * is followed by a new export.
   */
  async retakeSettingsAndRealData(folder) {
    for (const path of await this.repos()) {
      const original = join(this.codeRoot, path);
      for (const file of await this.#neededThoughIgnored(original)) {
        if (!/^(.*\.env|\.real_data)$/.test(basename(file))) continue;
        // Removed first, so that a table no longer exported does not stay.
        await rm(join(folder, path, file), { recursive: true, force: true });
        await this.#clone(join(original, file), join(folder, path, file));
      }
    }
  }

  async #neededThoughIgnored(checkout) {
    const ignored = await gitIn(checkout)('ls-files', '-z', '--others', '--ignored', '--exclude-standard', '--directory');
    return ignored.split('\0').filter((file) => file && isNeededThoughIgnored(file));
  }

  /** A copy-on-write clone where the disk can, so it takes no space. */
  async #clone(from, to) {
    await mkdir(dirname(to), { recursive: true });
    await cp(from, to, { recursive: true, mode: constants.COPYFILE_FICLONE, verbatimSymlinks: true });
  }

  /**
   * The generated files copied over were built from the checkout's source. Where
   * that has edits under way, builds them again from the committed source. A
   * build that fails leaves them for the session to sort out.
   */
  async #regenerate(original, copy) {
    const pending = (await gitIn(original)('status', '--porcelain', '-z', '--no-renames', '--untracked-files=all'))
      .split('\0').filter(Boolean).map((line) => line.slice(3))
      .filter((file) => file.endsWith('.dart') && !generatedSuffix.test(file));
    const packages = new Set();
    for (const file of pending) {
      let folder = dirname(file);
      while (folder !== '.' && !existsSync(join(copy, folder, 'pubspec.yaml'))) folder = dirname(folder);
      const pubspec = await readFile(join(copy, folder, 'pubspec.yaml'), 'utf8').catch(() => '');
      if (/^\s+build_runner:/m.test(pubspec)) packages.add(join(copy, folder));
    }
    if (packages.size === 0) return;
    for (const folder of packages) {
      await run(this.flutter, ['pub', 'run', 'build_runner', 'build', '--delete-conflicting-outputs'],
        { cwd: folder, maxBuffer: 256 * 1024 * 1024 })
        .catch((error) => console.error(`Generated files in ${folder} were not rebuilt: ${error.message}`));
    }
    // A fresh copy holds no work, so whatever the build changed that git sees goes.
    const git = gitIn(copy);
    await git('checkout', '--quiet', '--', '.');
    await git('clean', '-fdq');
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
   * The repos the session changed are checked against the others, so those must
   * be as current as the main it builds on. With nothing of its own, a repo can
   * simply follow.
   */
  async #moveUntouchedReposToMain(folder, unlanded) {
    const touched = new Set(unlanded.map(({ path }) => path));
    for (const path of await this.repos()) {
      const copy = join(folder, path);
      if (touched.has(path) || !existsSync(join(copy, '.git'))) continue;
      const main = await gitIn(join(this.codeRoot, path))('rev-parse', 'HEAD');
      await gitIn(copy)('checkout', '--quiet', '--detach', main);
    }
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

  /** Whether the copy has put work on main `since` then, and holds nothing main does not. */
  async hasLanded(id, { since }) {
    const runs = await this.#landedRuns(id, { since, earlier: [] });
    return runs.length > 0 && (await this.changes(id)).files.length === 0;
  }

  async landedInputs(id) {
    const saved = await readFile(join(this.folderOf(id), '.landed_inputs.json'), 'utf8').catch(() => null);
    return saved === null ? undefined : JSON.parse(saved);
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

  /** Rejects when the copy holds uncommitted changes, which no train would carry. */
  async checkCommitted(id) {
    const uncommitted = (await this.#unlanded(this.folderOf(id))).filter(({ changes }) => changes);
    if (uncommitted.length > 0) {
      throw new CannotLand(`Commit these in the copy first: ${uncommitted.map(({ copy }) => copy).join(', ')}`);
    }
  }

  /**
   * All repos or none: each is checked before any main moves. Resolves to the
   * paths that landed. Rejects with CannotLand, having moved no main, when a
   * step is the session's to take first.
   */
  async land(id, { keepsBuildOutput = false } = {}) {
    if (!existsSync(join(this.folderOf(id), '.complete'))) throw new CannotLand(`There is no copy of the code for ${id}.`);
    const unlanded = await this.#unlanded(this.folderOf(id));
    const uncommitted = unlanded.filter(({ changes }) => changes);
    if (uncommitted.length > 0) {
      throw new CannotLand(`Commit these in the copy first: ${uncommitted.map(({ copy }) => copy).join(', ')}`);
    }
    const behind = [];
    for (const repo of unlanded) {
      if (await repo.git('merge-base', 'HEAD', repo.main) !== repo.main) behind.push(repo);
    }
    // Before any rebase, so that one which stops on a conflict leaves them current too.
    if (behind.length > 0) await this.#moveUntouchedReposToMain(this.folderOf(id), unlanded);
    const rebased = [];
    for (const { path, copy, git, main } of behind) {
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
    const landedInputs = {};
    const revisions = new Map();
    let allInputsKnown = true;
    for (const { path, copy, git, main } of unlanded) {
      const revision = await git('rev-parse', 'HEAD');
      revisions.set(path, revision);
      const files = (await git('diff', '--name-only', '-z', main, revision)).split('\0').filter(Boolean);
      for (const file of files) {
        const entry = await git('ls-tree', revision, '--', `:(literal)${file}`);
        if (!/^100(?:644|755) blob /.test(entry)) {
          allInputsKnown = false;
          continue;
        }
        const result = await run(
          'git', ['-C', copy, 'cat-file', 'blob', `${revision}:${file}`],
          { encoding: 'buffer', maxBuffer: 256 * 1024 * 1024 },
        ).catch(() => null);
        if (!result) {
          allInputsKnown = false;
          continue;
        }
        landedInputs[join(path, file)] = createHash('sha256').update(result.stdout).digest('hex');
      }
    }
    const landedInputsPath = join(this.folderOf(id), '.landed_inputs.json');
    if (unlanded.length > 0) await rm(landedInputsPath, { force: true });
    for (const { path, original, main } of unlanded) {
      await gitIn(original)('merge', '--ff-only', '--quiet', revisions.get(path));
      // At once, since a later step can fail and landing again finds nothing new here.
      await this.recordLanded(this.folderOf(id), { repo: path, base: main, head: revisions.get(path), at: new Date().toISOString() });
    }
    for (const { path, original } of unlanded) {
      const inOriginal = gitIn(original);
      if (!await inOriginal('remote')) continue;
      await inOriginal('push', '--quiet').catch((error) => {
        throw new CannotLand(`${path} is on main here but was not pushed. Push it from ${original}. Git said: ${error.stderr?.trim()}`);
      });
    }
    if (allInputsKnown && Object.keys(landedInputs).length > 0) {
      await writeFile(landedInputsPath, JSON.stringify(landedInputs));
    }
    if (!keepsBuildOutput) await this.deleteBuildOutput(this.folderOf(id));
    return unlanded.map(({ path }) => path);
  }

  /**
   * Each package's `build/`: hundreds of MB a copy that the next build makes
   * again. The rest of a copy is mostly clones of the checkout, which take no space.
   */
  async deleteBuildOutput(folder) {
    for (const path of await this.repos()) {
      const copy = join(folder, path);
      if (!existsSync(join(copy, '.git'))) continue;
      const pubspecs = (await gitIn(copy)('ls-files', '-z', '--', ':(glob)**/pubspec.yaml')).split('\0').filter(Boolean);
      for (const pubspec of pubspecs) await rm(join(copy, dirname(pubspec), 'build'), { recursive: true, force: true });
    }
  }

  async #landedCommits(folder) {
    const saved = await readFile(join(folder, landedCommitsFile), 'utf8').catch(() => null);
    return saved === null ? [] : JSON.parse(saved);
  }

  async recordLanded(folder, landed) {
    await writeFile(join(folder, landedCommitsFile), JSON.stringify([...await this.#landedCommits(folder), landed]));
  }

  /**
   * The code a piece of feedback put on main: `earlier` runs of commits, kept
   * from when it was resolved before, and those its copy has landed `since`
   * work on it began. Null when there are none.
   */
  async landedChanges(id, { since, earlier = [] }) {
    const commits = await this.#landedRuns(id, { since, earlier });
    if (commits.length === 0) return null;
    return { commits, commitCount: await this.#commitCountOf(commits), repos: await this.#combinedDiffs(commits) };
  }

  /**
   * `landedChanges` with what its copy holds that has not landed, committed or
   * not. `commits` and `commitCount` still cover only the landed runs. Null when
   * there is neither.
   */
  async changesSoFar(id, { since, earlier = [] }) {
    const commits = await this.#landedRuns(id, { since, earlier });
    const unlanded = await this.#unlanded(this.folderOf(id));
    if (commits.length === 0 && unlanded.length === 0) return null;
    const pending = await Promise.all(unlanded.map(async ({ path, copy, git, main }) => ({
      repo: path, base: await git('merge-base', main, 'HEAD'), head: await this.#snapshotOf(copy),
    })));
    return {
      commits,
      commitCount: await this.#commitCountOf(commits),
      repos: await this.#combinedDiffs([...commits, ...pending]),
    };
  }

  /** The fingerprint of the copy when its diff was last sent for `id`. */
  async sentFingerprint(id) {
    return readFile(this.#sentFingerprintFile(id), 'utf8').catch(() => undefined);
  }

  async keepSentFingerprint(id, fingerprint) {
    await writeFile(this.#sentFingerprintFile(id), fingerprint);
  }

  #sentFingerprintFile(id) {
    return join(this.folderOf(id), `.sent_changes_${id.slice(0, 8)}`);
  }

  /** A commit of the copy's files as they are, made without touching its index. */
  async #snapshotOf(copy) {
    const index = await gitIn(copy)('rev-parse', '--path-format=absolute', '--git-path', 'index');
    const scratchIndex = `${index}.snapshot-${process.pid}`;
    try {
      // A copy of the index, so that unchanged files are not read again. It keeps
      // the index's time: git rereads a file no older than its index, and would
      // otherwise miss a same-size edit made just after a checkout.
      await cp(index, scratchIndex, { preserveTimestamps: true });
      const git = gitIn(copy, { GIT_INDEX_FILE: scratchIndex });
      await git('add', '--all');
      return await git('commit-tree', await git('write-tree'), '-p', 'HEAD', '-m', 'Unlanded, for a feedback diff');
    } finally {
      await rm(scratchIndex, { force: true });
    }
  }

  async #landedRuns(id, { since, earlier }) {
    const landed = (await this.#landedCommits(this.folderOf(id)))
      .filter(({ at }) => at >= since)
      .map(({ repo, base, head }) => ({ repo, base, head }));
    return [...new Map([...earlier, ...landed].map((run) => [`${run.repo} ${run.head}`, run])).values()];
  }

  async #commitCountOf(runs) {
    let commitCount = 0;
    for (const { repo, base, head } of runs) {
      commitCount += Number(await gitIn(join(this.codeRoot, repo))('rev-list', '--count', `${base}..${head}`));
    }
    return commitCount;
  }

  /**
   * Each repo's runs are combined into one diff without what others committed
   * between them. A run that changes lines of such a commit cannot be, and is
   * diffed on its own after the others.
   */
  async #combinedDiffs(runs) {
    const repos = [];
    for (const repo of [...new Set(runs.map((run) => run.repo))].sort()) {
      const git = gitIn(join(this.codeRoot, repo));
      const combined = [];
      for (const { base, head } of runs.filter((run) => run.repo === repo)) {
        const last = combined.at(-1);
        const tip = last && (last.tip === base ? head : await this.#applied(git, { onto: last.tip, base, head }));
        if (tip) last.tip = tip;
        else combined.push({ base, tip: head });
      }
      const diffs = [];
      for (const { base, tip } of combined) {
        diffs.push(await git(
          '-c', 'core.quotePath=false', 'diff', '--no-color', '--no-ext-diff', '--find-renames',
          '--src-prefix=a/', '--dst-prefix=b/', base, tip, '--', '.', ...secretFiles,
        ));
      }
      repos.push({ repo, diff: diffs.filter(Boolean).join('\n') });
    }
    return repos;
  }

  /** A commit holding `onto` with the change from `base` to `head` made to it, or null when they conflict. */
  async #applied(git, { onto, base, head }) {
    const tree = await git('merge-tree', '--write-tree', `--merge-base=${base}`, onto, head).catch((error) => {
      if (error.code === 1) return null;
      throw error;
    });
    return tree && git('commit-tree', tree, '-p', onto, '-m', 'Combined for a feedback diff');
  }

  /** A copy stays while any of its items does. Resolves to the names of the copies it removed. */
  async prune(idsToKeep) {
    if (!existsSync(this.root)) return [];
    const kept = new Set([...idsToKeep, stagingId].map((id) => basename(this.folderOf(id))));
    const names = await readdir(this.root);
    for (const name of names) {
      if (name.endsWith(halfRemoved)) await this.#delete(join(this.root, name));
      if (isIdName(name) && !kept.has(name)) await unlink(join(this.root, name));
    }
    const removed = [];
    for (const name of names.filter(isCopyName)) {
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
    if (verb === 'make') console.log(await copies.make(ids[0]));
    else if (verb === 'join') await copies.join(ids[0], ids[1]);
    else if (verb === 'check') await copies.check(ids[0]);
    else if (verb === 'check-committed') await copies.checkCommitted(ids[0]);
    else if (verb === 'changes') {
      const [id, since, earlier = '[]'] = ids;
      console.log(JSON.stringify(await copies.landedChanges(id, { since, earlier: JSON.parse(earlier) })));
    } else if (verb === 'prune') for (const name of await copies.prune(ids)) console.log(`Removed ${name}`);
    else throw new Error('Usage: feedback_copy.mjs make|join|check|changes|prune <id>...');
  } catch (error) {
    console.error(error instanceof CannotLand ? error.message : error);
    process.exitCode = 1;
  }
}
