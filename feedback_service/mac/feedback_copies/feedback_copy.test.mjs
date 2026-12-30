import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync } from 'node:fs';
import { chmod, mkdir, mkdtemp, readFile, readdir, realpath, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, beforeEach, test } from 'node:test';
import { FeedbackCopies } from './feedback_copy.mjs';

const id = '0a1b2c3d-0000-4000-8000-000000000000';
let root;
let copies;

const git = (path, ...args) =>
  execFileSync('git', ['-C', join(root, path), ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
const write = (path, text) => writeFile(join(root, path), text);
const read = (path) => readFile(join(root, path), 'utf8');
const commit = (path, message) => { git(path, 'add', '.'); git(path, 'commit', '-qm', message); };

async function repo(path, files) {
  await mkdir(join(root, path), { recursive: true });
  git(path, 'init', '-q', '-b', 'main');
  git(path, 'config', 'user.name', 'Test');
  git(path, 'config', 'user.email', 'test@example.com');
  for (const [file, text] of Object.entries(files)) await write(join(path, file), text);
  commit(path, 'first');
}

beforeEach(async () => {
  root = await realpath(await mkdtemp(join(tmpdir(), 'feedback_copies_')));
  copies = new FeedbackCopies(root);
  await repo('Flutter/app', { 'app.txt': 'one\n', 'other.txt': 'one\n', '.gitignore': '.env\nbuild/\n' });
  await repo('Flutter/shared', { 'shared.txt': 'one\n' });
  await repo('infra', { 'infra.txt': 'one\n' });
  await mkdir(join(root, 'plans'));
});
afterEach(() => rm(root, { recursive: true }));

test('a copy has every repo as committed, with its settings and without builds or edits under way', async () => {
  await write('Flutter/app/.env', 'secret');
  await mkdir(join(root, 'Flutter/app/build'));
  await write('Flutter/app/build/out', 'big');
  await write('Flutter/app/app.txt', 'half done');
  await repo('agent-rules', { 'rule.md': 'one\n' });
  await write('Flutter/app/.git/hooks/post-checkout', '#!/bin/sh\ntouch "$(git rev-parse --show-toplevel)/hook-ran"\n');
  await chmod(join(root, 'Flutter/app/.git/hooks/post-checkout'), 0o755);
  const folder = await copies.make(id);
  assert.equal(existsSync(join(folder, 'agent-rules')), false);
  assert.equal(existsSync(join(folder, 'Flutter/app/hook-ran')), false);
  assert.equal(folder, join(root, '.feedback_copies/copy_0a1b2c3d'));
  assert.equal(await realpath(join(root, '.feedback_copies/0a1b2c3d')), folder);
  assert.deepEqual((await readdir(join(folder, 'Flutter'))).sort(), ['app', 'shared']);
  assert.equal(await readFile(join(folder, 'Flutter/app/app.txt'), 'utf8'), 'one\n');
  assert.equal(await readFile(join(folder, 'Flutter/app/.env'), 'utf8'), 'secret');
  assert.equal(existsSync(join(folder, 'Flutter/app/build')), false);
  assert.equal(git('Flutter/app', 'branch', '--list').replace('* ', ''), 'main');

  await writeFile(join(folder, 'infra/infra.txt'), 'kept');
  assert.equal(await copies.make(id), folder);
  assert.equal(await readFile(join(folder, 'infra/infra.txt'), 'utf8'), 'kept');
});

test('generated files are rebuilt where the checkout has Dart edits under way', async () => {
  const flutter = join(root, 'fake_flutter.sh');
  await writeFile(flutter, '#!/bin/sh\necho rebuilt > lib/model.g.dart\necho stray > stray.txt\n');
  await chmod(flutter, 0o755);
  for (const path of ['Flutter/edited', 'Flutter/settled']) {
    await mkdir(join(root, path, 'lib'), { recursive: true });
    await repo(path, {
      'pubspec.yaml': 'dev_dependencies:\n  build_runner: any\n',
      'lib/model.dart': 'one\n',
      '.gitignore': '*.g.dart\n',
    });
    await write(`${path}/lib/model.g.dart`, 'from the checkout\n');
  }
  await write('Flutter/edited/lib/model.dart', 'half done\n');
  await write('Flutter/edited/lib/unfinished.dart', 'new\n');
  await write('Flutter/edited/lib/unfinished.g.dart', 'new\n');
  const folder = await new FeedbackCopies(root, { flutter }).make(id);
  assert.equal(await readFile(join(folder, 'Flutter/edited/lib/model.g.dart'), 'utf8'), 'rebuilt\n');
  assert.equal(await readFile(join(folder, 'Flutter/settled/lib/model.g.dart'), 'utf8'), 'from the checkout\n');
  assert.equal(existsSync(join(folder, 'Flutter/edited/lib/unfinished.g.dart')), false);
  assert.equal(existsSync(join(folder, 'Flutter/edited/stray.txt')), false);
  await copies.check(id);
});

test('work lands on main in every repo it touched, beside edits under way there', async () => {
  const copy = '.feedback_copies/0a1b2c3d';
  await copies.make(id);
  await copies.check(id);
  await write(`${copy}/Flutter/app/app.txt`, 'two\n');
  await assert.rejects(copies.check(id), /Flutter\/app: uncommitted changes/);
  await assert.rejects(copies.land(id), /Commit these in the copy first/);
  commit(`${copy}/Flutter/app`, 'second');
  await write(`${copy}/Flutter/shared/new.txt`, 'new\n');
  commit(`${copy}/Flutter/shared`, 'second');
  await assert.rejects(copies.check(id), /Flutter\/shared: 1 commits/);

  await write('Flutter/app/other.txt', 'someone else\n');
  assert.deepEqual(await copies.land(id), ['Flutter/app', 'Flutter/shared']);
  assert.equal(await read('Flutter/app/app.txt'), 'two\n');
  assert.equal(await read('Flutter/app/other.txt'), 'someone else\n');
  assert.equal(await read('Flutter/shared/new.txt'), 'new\n');
  assert.equal(git('Flutter/app', 'branch', '--show-current'), 'main');
  await copies.check(id);
  assert.deepEqual(await copies.land(id), []);
});

test('landing deletes the build output of every package in the copy', async () => {
  await mkdir(join(root, 'Flutter/nested/apps/one'), { recursive: true });
  await repo('Flutter/nested', { 'pubspec.yaml': 'name: nested\n', 'apps/one/pubspec.yaml': 'name: one\n', '.gitignore': 'build/\n' });
  const folder = await copies.make(id);
  const builds = ['Flutter/nested/build', 'Flutter/nested/apps/one/build'].map((path) => join(folder, path));
  for (const build of builds) await mkdir(build);
  await copies.land(id);
  assert.deepEqual(builds.map((build) => existsSync(build)), [false, false]);
});

test('landing records exact bytes and a later deletion clears stale evidence', async () => {
  const copy = '.feedback_copies/0a1b2c3d/Flutter/app';
  await copies.make(id);
  await write(`${copy}/app.txt`, 'mine\n');
  commit(copy, 'mine');
  await copies.land(id);
  assert.deepEqual(await copies.landedInputs(id), {
    'Flutter/app/app.txt': createHash('sha256').update('mine\n').digest('hex'),
  });
  await rm(join(root, copy, 'app.txt'));
  git(copy, 'add', '-A');
  git(copy, 'commit', '-qm', 'remove');
  await copies.land(id);
  assert.equal(await copies.landedInputs(id), undefined);
});

const changedLines = (diff) => diff.split('\n').filter((line) => /^[+-](?![+-])/.test(line));

test('what was landed reads as one diff, without what others committed in between', async () => {
  const folder = await copies.make(id);
  const since = new Date().toISOString();
  assert.equal(await copies.landedChanges(id, { since }), null);
  const commitInCopy = async (text, extra = {}) => {
    await writeFile(join(folder, 'Flutter/app/app.txt'), text);
    for (const [file, content] of Object.entries(extra)) await writeFile(join(folder, 'Flutter/app', file), content);
    execFileSync('git', ['-C', join(folder, 'Flutter/app'), 'add', '-f', '.']);
    execFileSync('git', ['-C', join(folder, 'Flutter/app'), '-c', 'user.name=T', '-c', 'user.email=t@example.com', 'commit', '-qm', 'mine']);
  };
  await commitInCopy('two\n', { '.env': 'PASSWORD=hunter2\n' });
  await copies.land(id);
  await write('Flutter/app/other.txt', 'someone else\n');
  commit('Flutter/app', 'theirs');
  execFileSync('git', ['-C', join(folder, 'Flutter/app'), 'checkout', '-q', '--detach', git('Flutter/app', 'rev-parse', 'HEAD')]);
  await commitInCopy('three\n');
  await copies.land(id);

  const changes = await copies.landedChanges(id, { since });
  assert.equal(changes.commitCount, 2);
  assert.deepEqual(changes.repos.map(({ repo }) => repo), ['Flutter/app']);
  assert.deepEqual(changedLines(changes.repos[0].diff), ['-one', '+three']);
  assert.doesNotMatch(changes.repos[0].diff, /hunter2|someone else/);
  assert.equal(await copies.landedChanges(id, { since: new Date(Date.now() + 1000).toISOString() }), null);
  // Kept from before, after the copy that landed them is gone.
  const again = await copies.landedChanges(id, { since: new Date(Date.now() + 1000).toISOString(), earlier: changes.commits });
  assert.deepEqual(again, changes);
});

test('the diff so far holds edits not yet landed, and counts only landed commits', async () => {
  const folder = await copies.make(id);
  const since = new Date().toISOString();
  assert.equal(await copies.changesSoFar(id, { since }), null);
  await writeFile(join(folder, 'Flutter/app/app.txt'), 'two\n');
  await writeFile(join(folder, 'Flutter/app/new.txt'), 'added\n');
  await writeFile(join(folder, 'Flutter/app/.env'), 'PASSWORD=hunter2\n');

  const uncommitted = await copies.changesSoFar(id, { since });
  assert.equal(uncommitted.commitCount, 0);
  assert.deepEqual(uncommitted.commits, []);
  assert.deepEqual(changedLines(uncommitted.repos[0].diff), ['-one', '+two', '+added']);
  assert.doesNotMatch(uncommitted.repos[0].diff, /hunter2/);
  // The copy's own index is left alone, so what is new still reads as untracked.
  assert.match(execFileSync('git', ['-C', join(folder, 'Flutter/app'), 'status', '--porcelain'], { encoding: 'utf8' }), /\?\? new\.txt/);
});

test('a run over lines that others changed since the last one is diffed on its own', async () => {
  const base = git('Flutter/app', 'rev-parse', 'HEAD');
  const commitText = async (text) => {
    await write('Flutter/app/app.txt', text);
    commit('Flutter/app', text.trim());
    return git('Flutter/app', 'rev-parse', 'HEAD');
  };
  const mine = await commitText('mine\n');
  const theirs = await commitText('theirs\n');
  const mineAgain = await commitText('mine again\n');
  const { repos, commitCount } = await copies.landedChanges(id, {
    since: '',
    earlier: [{ repo: 'Flutter/app', base, head: mine }, { repo: 'Flutter/app', base: theirs, head: mineAgain }],
  });
  assert.equal(commitCount, 2);
  assert.deepEqual(changedLines(repos[0].diff), ['-one', '+mine', '-theirs', '+mine again']);
});

test('nothing lands anywhere while one repo cannot', async () => {
  const copy = '.feedback_copies/0a1b2c3d';
  await copies.make(id);
  for (const path of ['Flutter/app', 'infra']) {
    await write(`${copy}/${path}/new.txt`, 'mine\n');
    commit(`${copy}/${path}`, 'mine');
  }
  const appMain = git('Flutter/app', 'rev-parse', 'HEAD');
  await write('infra/new.txt', 'theirs\n');
  await assert.rejects(copies.land(id), /infra has unfinished edits by someone else in files you changed: new.txt/);
  assert.equal(git('Flutter/app', 'rev-parse', 'HEAD'), appMain);
  assert.equal(await read('infra/new.txt'), 'theirs\n');
});

test('a main that moved is built on, and checked again, before anything lands', async () => {
  const copy = '.feedback_copies/0a1b2c3d';
  await copies.make(id);
  await write(`${copy}/Flutter/app/app.txt`, 'mine\n');
  commit(`${copy}/Flutter/app`, 'mine');
  await write('Flutter/app/other.txt', 'theirs\n');
  commit('Flutter/app', 'theirs');
  await write('Flutter/shared/shared.txt', 'theirs\n');
  commit('Flutter/shared', 'theirs');
  await assert.rejects(copies.land(id), /Run the checks again/);
  // The checks would otherwise build the new app against the old shared code.
  assert.equal(await read(`${copy}/Flutter/shared/shared.txt`), 'theirs\n');
  assert.equal(await read('Flutter/app/app.txt'), 'one\n');
  assert.deepEqual(await copies.land(id), ['Flutter/app']);
  assert.deepEqual([await read('Flutter/app/app.txt'), await read('Flutter/app/other.txt')], ['mine\n', 'theirs\n']);

  await write(`${copy}/Flutter/app/app.txt`, 'mine again\n');
  commit(`${copy}/Flutter/app`, 'mine again');
  await write('Flutter/app/app.txt', 'theirs again\n');
  commit('Flutter/app', 'theirs again');
  await assert.rejects(copies.land(id), /same lines as you in Flutter\/app/);
  await assert.rejects(copies.land(id), /Commit these in the copy first/);
  await write(`${copy}/Flutter/app/app.txt`, 'both\n');
  git(`${copy}/Flutter/app`, 'add', '.');
  git(`${copy}/Flutter/app`, '-c', 'core.editor=true', 'rebase', '--continue');
  assert.deepEqual(await copies.land(id), ['Flutter/app']);
  assert.equal(await read('Flutter/app/app.txt'), 'both\n');
});

test('what lands is pushed where there is a remote', async () => {
  execFileSync('git', ['init', '-q', '--bare', join(root, 'remote.git')]);
  git('infra', 'remote', 'add', 'origin', join(root, 'remote.git'));
  git('infra', 'push', '-q', '-u', 'origin', 'main');
  await copies.make(id);
  await write('.feedback_copies/0a1b2c3d/infra/infra.txt', 'two\n');
  commit('.feedback_copies/0a1b2c3d/infra', 'second');
  await copies.land(id);
  assert.equal(git('remote.git', 'rev-parse', 'main'), git('infra', 'rev-parse', 'HEAD'));
});

test('copies nobody needs go, and what never landed is kept as a patch', async () => {
  const kept = 'ffffffff-0000-4000-8000-000000000000';
  await copies.make(id);
  await copies.make(kept);
  await write('.feedback_copies/0a1b2c3d/infra/infra.txt', 'dropped\n');
  assert.deepEqual(await copies.prune([kept]), ['copy_0a1b2c3d']);
  assert.deepEqual((await readdir(join(root, '.feedback_copies'))).sort(), ['copy_ffffffff', 'ffffffff', 'removed']);
  assert.equal(git('infra', 'worktree', 'list').split('\n').length, 2);
  git('infra', 'apply', join(root, '.feedback_copies/removed/copy_0a1b2c3d_infra.patch'));
  assert.equal(await read('infra/infra.txt'), 'dropped\n');
  assert.deepEqual(await copies.prune([]), ['copy_ffffffff']);
  await assert.rejects(copies.land(kept), /no copy of the code/);
  // What an interrupted removal left is cleared, not taken for a session's work.
  await mkdir(join(root, '.feedback_copies/copy_0a1b2c3d.removing/infra'), { recursive: true });
  assert.deepEqual(await copies.prune([]), []);
  assert.deepEqual(await readdir(join(root, '.feedback_copies')), ['removed']);
});

const second = '1111aaaa-0000-4000-8000-000000000000';
const third = '2222bbbb-0000-4000-8000-000000000000';

test('feedback given to a session at work checks and lands in the copy that is there', async () => {
  const folder = await copies.make(id);
  await writeFile(join(folder, 'infra/infra.txt'), 'two\n');
  await copies.join(second, id);
  // The one that joined can be what the next is matched with.
  await copies.join(third, second);
  assert.equal(await read('.feedback_copies/2222bbbb/infra/infra.txt'), 'two\n');
  for (const each of [id, second, third]) await assert.rejects(copies.check(each), /infra: uncommitted changes/);
  commit('.feedback_copies/copy_0a1b2c3d/infra', 'second');
  assert.deepEqual(await copies.land(second), ['infra']);
  assert.equal(await read('infra/infra.txt'), 'two\n');
  for (const each of [id, second, third]) await copies.check(each);
});

test('nothing can join feedback that has no copy', async () => {
  await assert.rejects(copies.join(second, id), /has no copy of the code to share/);
  assert.equal(existsSync(join(root, '.feedback_copies/1111aaaa')), false);
});

test('a copy outlives the feedback it was made for while others work in it', async () => {
  const folder = await copies.make(id);
  await copies.join(second, id);
  await writeFile(join(folder, 'infra/infra.txt'), 'half done\n');
  assert.deepEqual(await copies.prune([second]), []);
  assert.deepEqual((await readdir(join(root, '.feedback_copies'))).sort(), ['1111aaaa', 'copy_0a1b2c3d']);
  // Reopened meanwhile, the first gets a new one. The last one left goes on in the old.
  const own = await copies.make(id);
  assert.equal(own, join(root, '.feedback_copies/copy_0a1b2c3d_2'));
  assert.equal(await copies.make(second), folder);
  assert.deepEqual(await copies.prune([id]), ['copy_0a1b2c3d']);
  assert.deepEqual(await readdir(join(root, '.feedback_copies/removed')), ['copy_0a1b2c3d_infra.patch']);
  assert.deepEqual(await copies.prune([]), ['copy_0a1b2c3d_2']);
  assert.equal(git('infra', 'worktree', 'list').split('\n').length, 1);
});

test('feedback that leaves a shared copy gets its own, with a way back to what was begun', async () => {
  const shared = await copies.make(id);
  await copies.join(second, id);
  await writeFile(join(shared, 'infra/infra.txt'), 'half done\n');
  const own = await copies.make(second);
  assert.equal(own, join(root, '.feedback_copies/copy_1111aaaa'));
  assert.equal(await readFile(join(own, 'infra/infra.txt'), 'utf8'), 'one\n');
  assert.equal(await readFile(join(own, 'earlier_copy/infra/infra.txt'), 'utf8'), 'half done\n');
  await copies.check(second);
  await assert.rejects(copies.check(id), /not on main yet/);
  assert.deepEqual(await copies.prune([second]), ['copy_0a1b2c3d']);
  assert.equal(await copies.make(second), own);
});

test('a copy that was never finished is made again', async () => {
  await mkdir(join(root, '.feedback_copies/copy_0a1b2c3d/infra'), { recursive: true });
  const folder = await copies.make(id);
  assert.equal(folder, join(root, '.feedback_copies/copy_0a1b2c3d'));
  assert.equal(await readFile(join(folder, 'infra/infra.txt'), 'utf8'), 'one\n');
});
