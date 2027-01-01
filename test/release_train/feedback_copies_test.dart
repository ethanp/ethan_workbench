import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/release_train/feedback_copies.dart';

import '../support/git_workspace.dart';

const id = '0a1b2c3d-0000-4000-8000-000000000000';
const second = '1111aaaa-0000-4000-8000-000000000000';
const third = '2222bbbb-0000-4000-8000-000000000000';
const copy = '.feedback_copies/0a1b2c3d';

late GitWorkspace workspace;
late FeedbackCopies copies;

Matcher cannotLand(Pattern message) => throwsA(
  isA<CannotLand>().having(
    (error) => error.message,
    'message',
    contains(message),
  ),
);

List<String> changedLines(Object? changes, [int repo = 0]) =>
    (((changes! as Map)['repos'] as List)[repo]['diff'] as String)
        .split('\n')
        .where((line) => RegExp(r'^[+-](?![+-])').hasMatch(line))
        .toList();

String now() => DateTime.now().toUtc().toIso8601String();

void main() {
  setUp(() {
    workspace = GitWorkspace();
    copies = FeedbackCopies(workspace.root);
    workspace.repo('Flutter/app', {
      'app.txt': 'one\n',
      'other.txt': 'one\n',
      '.gitignore': '.env\nbuild/\n',
    });
    workspace.repo('Flutter/shared', {'shared.txt': 'one\n'});
    workspace.repo('infra', {'infra.txt': 'one\n'});
    Directory(workspace.at('plans')).createSync();
  });
  tearDown(() => workspace.delete());

  test('a copy has every repo as committed, with its settings and without '
      'builds or edits under way', () async {
    workspace.write('Flutter/app/.env', 'secret');
    workspace.write('Flutter/app/build/out', 'big');
    workspace.write('Flutter/app/app.txt', 'half done');
    workspace.repo('agent-rules', {'rule.md': 'one\n'});
    workspace.write(
      'Flutter/app/.git/hooks/post-checkout',
      '#!/bin/sh\ntouch "\$(git rev-parse --show-toplevel)/hook-ran"\n',
    );
    Process.runSync('chmod', [
      '755',
      workspace.at('Flutter/app/.git/hooks/post-checkout'),
    ]);
    final String folder = await copies.make(id);
    const made = '.feedback_copies/copy_0a1b2c3d';
    expect(folder, workspace.at(made));
    expect(Link(workspace.at(copy)).resolveSymbolicLinksSync(), folder);
    expect(workspace.exists('$made/agent-rules'), isFalse);
    expect(workspace.exists('$made/Flutter/app/hook-ran'), isFalse);
    expect(workspace.names('$made/Flutter'), ['app', 'shared']);
    expect(workspace.read('$made/Flutter/app/app.txt'), 'one\n');
    expect(workspace.read('$made/Flutter/app/.env'), 'secret');
    expect(workspace.exists('$made/Flutter/app/build'), isFalse);
    expect(
      workspace.git('Flutter/app', ['branch', '--list']).replaceAll('* ', ''),
      'main',
    );

    workspace.write('$made/infra/infra.txt', 'kept');
    expect(await copies.make(id), folder);
    expect(workspace.read('$made/infra/infra.txt'), 'kept');
  });

  test('generated files are rebuilt where the checkout has Dart edits under '
      'way', () async {
    workspace.write(
      'fake_flutter.sh',
      '#!/bin/sh\necho rebuilt > lib/model.g.dart\necho stray > stray.txt\n',
    );
    Process.runSync('chmod', ['755', workspace.at('fake_flutter.sh')]);
    for (final package in ['Flutter/edited', 'Flutter/settled']) {
      workspace.repo(package, {
        'pubspec.yaml': 'dev_dependencies:\n  build_runner: any\n',
        'lib/model.dart': 'one\n',
        '.gitignore': '*.g.dart\n',
      });
      workspace.write('$package/lib/model.g.dart', 'from the checkout\n');
    }
    workspace.write('Flutter/edited/lib/model.dart', 'half done\n');
    workspace.write('Flutter/edited/lib/unfinished.dart', 'new\n');
    workspace.write('Flutter/edited/lib/unfinished.g.dart', 'new\n');
    await FeedbackCopies(
      workspace.root,
      flutter: workspace.at('fake_flutter.sh'),
    ).make(id);
    expect(
      workspace.read('$copy/Flutter/edited/lib/model.g.dart'),
      'rebuilt\n',
    );
    expect(
      workspace.read('$copy/Flutter/settled/lib/model.g.dart'),
      'from the checkout\n',
    );
    expect(
      workspace.exists('$copy/Flutter/edited/lib/unfinished.g.dart'),
      isFalse,
    );
    expect(workspace.exists('$copy/Flutter/edited/stray.txt'), isFalse);
    await copies.check(id);
  });

  test('work lands on main in every repo it touched, beside edits under way '
      'there', () async {
    await copies.make(id);
    await copies.check(id);
    workspace.write('$copy/Flutter/app/app.txt', 'two\n');
    await expectLater(
      copies.check(id),
      cannotLand('Flutter/app: uncommitted changes'),
    );
    await expectLater(
      copies.land(id),
      cannotLand('Commit these in the copy first'),
    );
    workspace.commit('$copy/Flutter/app', 'second');
    workspace.write('$copy/Flutter/shared/new.txt', 'new\n');
    workspace.commit('$copy/Flutter/shared', 'second');
    await expectLater(
      copies.check(id),
      cannotLand('Flutter/shared: 1 commits'),
    );

    workspace.write('Flutter/app/other.txt', 'someone else\n');
    expect(await copies.land(id), ['Flutter/app', 'Flutter/shared']);
    expect(workspace.read('Flutter/app/app.txt'), 'two\n');
    expect(workspace.read('Flutter/app/other.txt'), 'someone else\n');
    expect(workspace.read('Flutter/shared/new.txt'), 'new\n');
    expect(workspace.git('Flutter/app', ['branch', '--show-current']), 'main');
    await copies.check(id);
    expect(await copies.land(id), isEmpty);
  });

  test(
    'landing deletes the build output of every package in the copy',
    () async {
      workspace.repo('Flutter/nested', {
        'pubspec.yaml': 'name: nested\n',
        'apps/one/pubspec.yaml': 'name: one\n',
        '.gitignore': 'build/\n',
      });
      await copies.make(id);
      final builds = [
        '$copy/Flutter/nested/build/out',
        '$copy/Flutter/nested/apps/one/build/out',
      ];
      for (final build in builds) {
        workspace.write(build, 'big');
      }
      await copies.land(id);
      expect(builds.where(workspace.exists), isEmpty);
    },
  );

  test('landing records exact bytes and a later deletion clears stale '
      'evidence', () async {
    await copies.make(id);
    workspace.write('$copy/Flutter/app/app.txt', 'mine\n');
    workspace.commit('$copy/Flutter/app', 'mine');
    await copies.land(id);
    expect(copies.landedInputs(id), {
      'Flutter/app/app.txt': '${sha256.convert(utf8.encode('mine\n'))}',
    });
    File(workspace.at('$copy/Flutter/app/app.txt')).deleteSync();
    workspace.git('$copy/Flutter/app', ['add', '-A']);
    workspace.git('$copy/Flutter/app', ['commit', '-qm', 'remove']);
    await copies.land(id);
    expect(copies.landedInputs(id), isNull);
  });

  test('what was landed reads as one diff, without what others committed in '
      'between', () async {
    await copies.make(id);
    final String since = now();
    expect(await copies.landedChanges(id, since: since), isNull);
    const app = '$copy/Flutter/app';
    void commitInCopy(String text, {String? settings}) {
      workspace.write('$app/app.txt', text);
      if (settings != null) workspace.write('$app/.env', settings);
      workspace.git(app, ['add', '-f', '.']);
      workspace.git(app, ['commit', '-qm', 'mine']);
    }

    commitInCopy('two\n', settings: 'PASSWORD=hunter2\n');
    await copies.land(id);
    workspace.write('Flutter/app/other.txt', 'someone else\n');
    workspace.commit('Flutter/app', 'theirs');
    workspace.git(app, [
      'checkout',
      '-q',
      '--detach',
      workspace.git('Flutter/app', ['rev-parse', 'HEAD']),
    ]);
    commitInCopy('three\n');
    await copies.land(id);

    final Map<String, Object> changes = (await copies.landedChanges(
      id,
      since: since,
    ))!;
    expect(changes['commitCount'], 2);
    expect(changedLines(changes), ['-one', '+three']);
    expect(jsonEncode(changes), isNot(contains('hunter2')));
    expect(jsonEncode(changes), isNot(contains('someone else')));
    final String later = DateTime.now()
        .add(const Duration(seconds: 1))
        .toUtc()
        .toIso8601String();
    expect(await copies.landedChanges(id, since: later), isNull);
    // Kept from before, after the copy that landed them is gone.
    final again = await copies.landedChanges(
      id,
      since: later,
      earlier: [
        for (final range in changes['commits']! as List)
          CommitRange.fromJson(range as Map<String, dynamic>),
      ],
    );
    expect(again, changes);
  });

  test('the diff so far holds edits not yet landed, and counts only landed '
      'commits', () async {
    await copies.make(id);
    final String since = now();
    expect(await copies.changesSoFar(id, since: since), isNull);
    workspace.write('$copy/Flutter/app/app.txt', 'two\n');
    workspace.write('$copy/Flutter/app/new.txt', 'added\n');
    workspace.write('$copy/Flutter/app/.env', 'PASSWORD=hunter2\n');

    final uncommitted = (await copies.changesSoFar(id, since: since))!;
    expect(uncommitted['commitCount'], 0);
    expect(uncommitted['commits'], isEmpty);
    expect(changedLines(uncommitted), ['-one', '+two', '+added']);
    expect(jsonEncode(uncommitted), isNot(contains('hunter2')));
    // The copy's own index is left alone, so what is new still reads as
    // untracked.
    expect(
      workspace.git('$copy/Flutter/app', ['status', '--porcelain']),
      contains('?? new.txt'),
    );
  });

  test('the counts leave out whitespace changes and zz_ scratch files, but '
      'not new files', () async {
    await copies.make(id);
    workspace.write('$copy/Flutter/app/app.txt', '    one\n');
    workspace.write('$copy/Flutter/app/new.txt', 'added\n');
    workspace.write('$copy/Flutter/app/test/zz_merged.dart', 'a\nb\nc\n');

    final changes = (await copies.changesSoFar(id, since: now()))!;
    final repo = (changes['repos']! as List).single as Map;
    expect((repo['added'], repo['removed']), (1, 0));
    // The diff itself still shows them.
    expect(repo['diff'], contains('zz_merged.dart'));
  });

  test('a run over lines that others changed since the last one is diffed on '
      'its own', () async {
    final String base = workspace.git('Flutter/app', ['rev-parse', 'HEAD']);
    String commitText(String text) {
      workspace.write('Flutter/app/app.txt', text);
      workspace.commit('Flutter/app', text.trim());
      return workspace.git('Flutter/app', ['rev-parse', 'HEAD']);
    }

    final String mine = commitText('mine\n');
    final String theirs = commitText('theirs\n');
    final String mineAgain = commitText('mine again\n');
    await copies.make(id);
    final changes = (await copies.landedChanges(
      id,
      since: '',
      earlier: [
        CommitRange(repo: 'Flutter/app', base: base, head: mine),
        CommitRange(repo: 'Flutter/app', base: theirs, head: mineAgain),
      ],
    ))!;
    expect(changes['commitCount'], 2);
    expect(changedLines(changes), ['-one', '+mine', '-theirs', '+mine again']);
  });

  test('nothing lands anywhere while one repo cannot', () async {
    await copies.make(id);
    for (final repo in ['Flutter/app', 'infra']) {
      workspace.write('$copy/$repo/new.txt', 'mine\n');
      workspace.commit('$copy/$repo', 'mine');
    }
    final String appMain = workspace.git('Flutter/app', ['rev-parse', 'HEAD']);
    workspace.write('infra/new.txt', 'theirs\n');
    await expectLater(
      copies.land(id),
      cannotLand(
        'infra has unfinished edits by someone else in files you changed: new.txt',
      ),
    );
    expect(workspace.git('Flutter/app', ['rev-parse', 'HEAD']), appMain);
    expect(workspace.read('infra/new.txt'), 'theirs\n');
  });

  test('a main that moved is built on, and checked again, before anything '
      'lands', () async {
    await copies.make(id);
    void commitTo(String repo, String file, String text) {
      workspace.write('$repo/$file', text);
      workspace.commit(repo, text.trim());
    }

    commitTo('$copy/Flutter/app', 'app.txt', 'mine\n');
    commitTo('Flutter/app', 'other.txt', 'theirs\n');
    commitTo('Flutter/shared', 'shared.txt', 'theirs\n');
    await expectLater(copies.land(id), cannotLand('Run the checks again'));
    // The checks would otherwise build the new app against the old shared code.
    expect(workspace.read('$copy/Flutter/shared/shared.txt'), 'theirs\n');
    expect(workspace.read('Flutter/app/app.txt'), 'one\n');
    expect(await copies.land(id), ['Flutter/app']);
    expect(workspace.read('Flutter/app/app.txt'), 'mine\n');
    expect(workspace.read('Flutter/app/other.txt'), 'theirs\n');

    commitTo('$copy/Flutter/app', 'app.txt', 'mine again\n');
    commitTo('Flutter/app', 'app.txt', 'theirs again\n');
    await expectLater(
      copies.land(id),
      cannotLand('same lines as you in Flutter/app'),
    );
    await expectLater(
      copies.land(id),
      cannotLand('Commit these in the copy first'),
    );
    workspace.write('$copy/Flutter/app/app.txt', 'both\n');
    workspace.git('$copy/Flutter/app', ['add', '.']);
    workspace.git('$copy/Flutter/app', [
      '-c',
      'core.editor=true',
      'rebase',
      '--continue',
    ]);
    expect(await copies.land(id), ['Flutter/app']);
    expect(workspace.read('Flutter/app/app.txt'), 'both\n');
  });

  test('what lands is pushed where there is a remote', () async {
    Process.runSync('git', [
      'init',
      '-q',
      '--bare',
      workspace.at('remote.git'),
    ]);
    workspace.git('infra', [
      'remote',
      'add',
      'origin',
      workspace.at('remote.git'),
    ]);
    workspace.git('infra', ['push', '-q', '-u', 'origin', 'main']);
    await copies.make(id);
    workspace.write('$copy/infra/infra.txt', 'two\n');
    workspace.commit('$copy/infra', 'second');
    await copies.land(id);
    expect(
      workspace.git('remote.git', ['rev-parse', 'main']),
      workspace.git('infra', ['rev-parse', 'HEAD']),
    );
  });

  test(
    'copies nobody needs go, and what never landed is kept as a patch',
    () async {
      const kept = 'ffffffff-0000-4000-8000-000000000000';
      await copies.make(id);
      await copies.make(kept);
      workspace.write('$copy/infra/infra.txt', 'dropped\n');
      expect(await copies.prune([kept]), ['copy_0a1b2c3d']);
      expect(workspace.names('.feedback_copies'), [
        'copy_ffffffff',
        'ffffffff',
        'removed',
      ]);
      expect(
        workspace.git('infra', ['worktree', 'list']).split('\n').length,
        2,
      );
      workspace.git('infra', [
        'apply',
        workspace.at('.feedback_copies/removed/copy_0a1b2c3d_infra.patch'),
      ]);
      expect(workspace.read('infra/infra.txt'), 'dropped\n');
      expect(await copies.prune([]), ['copy_ffffffff']);
      await expectLater(copies.land(kept), cannotLand('no copy of the code'));
      // What an interrupted removal left is cleared, not taken for a session's
      // work.
      Directory(workspace.at('.feedback_copies/copy_0a1b2c3d.removing/infra'))
          .createSync(recursive: true);
      expect(await copies.prune([]), isEmpty);
      expect(workspace.names('.feedback_copies'), ['removed']);
    },
  );

  test('feedback given to a session at work checks and lands in the copy that '
      'is there', () async {
    await copies.make(id);
    workspace.write('$copy/infra/infra.txt', 'two\n');
    await copies.join(second, id);
    // The one that joined can be what the next is matched with.
    await copies.join(third, second);
    expect(
      workspace.read('.feedback_copies/2222bbbb/infra/infra.txt'),
      'two\n',
    );
    for (final each in [id, second, third]) {
      await expectLater(
        copies.check(each),
        cannotLand('infra: uncommitted changes'),
      );
    }
    workspace.commit('$copy/infra', 'second');
    expect(await copies.land(second), ['infra']);
    expect(workspace.read('infra/infra.txt'), 'two\n');
    for (final each in [id, second, third]) {
      await copies.check(each);
    }
  });

  test('nothing can join feedback that has no copy', () async {
    await expectLater(
      copies.join(second, id),
      cannotLand('has no copy of the code to share'),
    );
    expect(workspace.exists('.feedback_copies/1111aaaa'), isFalse);
  });

  test(
    'a copy outlives the feedback it was made for while others work in it',
    () async {
      final String folder = await copies.make(id);
      await copies.join(second, id);
      workspace.write('$copy/infra/infra.txt', 'half done\n');
      expect(await copies.prune([second]), isEmpty);
      expect(workspace.names('.feedback_copies'), [
        '1111aaaa',
        'copy_0a1b2c3d',
      ]);
      // Reopened meanwhile, the first gets a new one. The last one left goes on
      // in the old.
      final String own = await copies.make(id);
      expect(own, workspace.at('.feedback_copies/copy_0a1b2c3d_2'));
      expect(await copies.make(second), folder);
      expect(await copies.prune([id]), ['copy_0a1b2c3d']);
      expect(workspace.names('.feedback_copies/removed'), [
        'copy_0a1b2c3d_infra.patch',
      ]);
      expect(await copies.prune([]), ['copy_0a1b2c3d_2']);
      expect(
        workspace.git('infra', ['worktree', 'list']).split('\n').length,
        1,
      );
    },
  );

  test('feedback that leaves a shared copy gets its own, with a way back to '
      'what was begun', () async {
    final String shared = await copies.make(id);
    await copies.join(second, id);
    workspace.write('$copy/infra/infra.txt', 'half done\n');
    final String own = await copies.make(second);
    expect(own, workspace.at('.feedback_copies/copy_1111aaaa'));
    const ownCopy = '.feedback_copies/copy_1111aaaa';
    expect(workspace.read('$ownCopy/infra/infra.txt'), 'one\n');
    expect(
      workspace.read('$ownCopy/earlier_copy/infra/infra.txt'),
      'half done\n',
    );
    expect(shared, isNot(own));
    await copies.check(second);
    await expectLater(copies.check(id), cannotLand('not on main yet'));
    expect(await copies.prune([second]), ['copy_0a1b2c3d']);
    expect(await copies.make(second), own);
  });

  test('a copy that was never finished is made again', () async {
    Directory(workspace.at('.feedback_copies/copy_0a1b2c3d/infra'))
        .createSync(recursive: true);
    expect(
      await copies.make(id),
      workspace.at('.feedback_copies/copy_0a1b2c3d'),
    );
    expect(workspace.read('$copy/infra/infra.txt'), 'one\n');
  });
}
