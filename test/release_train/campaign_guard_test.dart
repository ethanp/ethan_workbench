import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/release_train/campaign_guard.dart';
import 'package:workbench/release_train/train_queue.dart';

import '../support/git_workspace.dart';

const _item = 'aaaaaaaa-1111-4111-8111-111111111111';
const _copy = 'copy_aaaaaaaa/Flutter/workbench';
const _guide = 'docs/product/PRODUCT.md';

void main() {
  late GitWorkspace workspace;
  late String base;
  late Map<String, dynamic> item;
  late Map<String, dynamic> campaign;
  late List<String> worse;
  late int measurements;

  setUp(() {
    workspace = GitWorkspace()
      ..repo(_copy, {
        'lib/screen.dart': 'wide',
        _guide: '# Workbench\n\n## What this app is for\n\nShipping.\n',
      });
    base = workspace.git(_copy, ['rev-parse', 'HEAD']);
    item = {'id': _item, 'campaignId': 'c', 'campaignStep': 'change'};
    campaign = {'state': 'running'};
    worse = [];
    measurements = 0;
  });
  tearDown(() => workspace.delete());

  Future<String?> refusalAfterCommitting(
    Map<String, String> files, {
    String? secondRepo,
  }) {
    for (final MapEntry(key: file, value: text) in files.entries) {
      workspace.write('$_copy/$file', text);
    }
    workspace.commit(_copy, 'change');
    final commits = RiderCommits(
      base: base,
      head: workspace.git(_copy, ['rev-parse', 'HEAD']),
    );
    return CampaignGuard(
      copiesRoot: workspace.root,
      feedbackItems: () async => [item],
      campaign: (_) async => campaign,
      workbenchBefore: (_) async => workspace.root,
      measuredAgainst:
          ({required before, required after, required changed}) async {
            measurements++;
            return worse;
          },
      passesFile: workspace.at('passes.jsonl'),
    ).refusal(
      QueuedRider(
        name: 'copy_aaaaaaaa',
        apps: const ['workbench'],
        heads: {'Flutter/workbench': commits, ?secondRepo: commits},
        queuedAt: '2026-12-24T09:00:00Z',
      ),
      itemPrefixes: const ['aaaaaaaa'],
    );
  }

  test('a change outside Workbench does not land', () async {
    expect(
      await refusalAfterCommitting({
        'lib/screen.dart': 'narrow',
      }, secondRepo: 'Flutter/finances'),
      contains('Flutter/finances'),
    );
  });

  test('an idle cycle lands only in the app it is about, and only once I '
      'answered', () async {
    campaign = {'state': 'running', 'app': 'books', 'isIdleCycle': true};
    item['asksFirst'] = true;
    expect(
      await refusalAfterCommitting({'lib/screen.dart': 'narrow'}),
      contains('only Flutter/books'),
    );

    const String books = 'copy_aaaaaaaa/Flutter/books';
    workspace.repo(books, {'lib/shelf.dart': 'long'});
    final String before = workspace.git(books, ['rev-parse', 'HEAD']);
    workspace
      ..write('$books/lib/shelf.dart', 'short')
      ..commit(books, 'change');
    Future<String?> refusal() =>
        CampaignGuard(
          copiesRoot: workspace.root,
          feedbackItems: () async => [item],
          campaign: (_) async => campaign,
          workbenchBefore: (_) async => workspace.root,
          measuredAgainst:
              ({required before, required after, required changed}) async {
                measurements++;
                return worse;
              },
          passesFile: workspace.at('passes.jsonl'),
        ).refusal(
          QueuedRider(
            name: 'copy_aaaaaaaa',
            apps: const ['books'],
            heads: {
              'Flutter/books': RiderCommits(
                base: before,
                head: workspace.git(books, ['rev-parse', 'HEAD']),
              ),
            },
            queuedAt: '2026-12-24T09:00:00Z',
          ),
          itemPrefixes: const ['aaaaaaaa'],
        );
    expect(await refusal(), contains('AskUserQuestion'));
    item['hasAnsweredQuestion'] = true;
    expect(await refusal(), isNull);
    expect(measurements, 0, reason: 'only Workbench has a sample world');
  });

  test('what the app is for changes only with an approved build', () async {
    final Map<String, String> rewritten = {
      _guide: '# Workbench\n\n## What this app is for\n\nEverything.\n',
    };
    expect(await refusalAfterCommitting(rewritten), contains('approved'));

    item['designFirst'] = true;
    expect(
      await refusalAfterCommitting({'note.md': 'again'}),
      isNull,
      reason: 'its build was approved',
    );
  });

  test('a server change needs my answer', () async {
    final Map<String, String> server = {
      'lib/feedback_service/server/feedback_store.dart': 'stored',
    };
    expect(await refusalAfterCommitting(server), contains('AskUserQuestion'));

    item['hasAnsweredQuestion'] = true;
    expect(await refusalAfterCommitting({'note.md': 'again'}), isNull);
  });

  test('a screen that got worse does not land', () async {
    worse = ['after_phone_dashboard.png: The title overflows.'];
    expect(
      await refusalAfterCommitting({'lib/screen.dart': 'overflowing'}),
      contains('overflows'),
    );
  });

  test('the same commits are measured once', () async {
    expect(await refusalAfterCommitting({'lib/screen.dart': 'narrow'}), isNull);
    final guard = CampaignGuard(
      copiesRoot: workspace.root,
      feedbackItems: () async => [item],
      campaign: (_) async => {'state': 'running'},
      workbenchBefore: (_) async => workspace.root,
      measuredAgainst:
          ({required before, required after, required changed}) async {
            measurements++;
            return worse;
          },
      passesFile: workspace.at('passes.jsonl'),
    );
    await guard.refusal(
      QueuedRider(
        name: 'copy_aaaaaaaa',
        apps: const [],
        heads: {
          'Flutter/workbench': RiderCommits(
            base: base,
            head: workspace.git(_copy, ['rev-parse', 'HEAD']),
          ),
        },
        queuedAt: '2026-12-24T09:00:00Z',
      ),
      itemPrefixes: const ['aaaaaaaa'],
    );
    expect(measurements, 1);
  });

  test('my own changes are not held to a campaign\'s limits', () async {
    item = {'id': _item};
    expect(
      await refusalAfterCommitting({
        'lib/screen.dart': 'anything',
      }, secondRepo: 'Flutter/finances'),
      isNull,
    );
    expect(measurements, 0);
  });
}
