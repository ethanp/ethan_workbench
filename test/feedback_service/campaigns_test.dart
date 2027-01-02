import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback/update_turn.dart';
import 'package:workbench/feedback_service/campaign.dart';
import 'package:workbench/feedback_service/random_id.dart';

import '../support/feedback_service_process.dart';
import '../support/win_design_sample.dart';

const _heads = {'infra': 'i1', 'workouts': 'w1'};

void main() {
  late FeedbackServiceProcess service;
  late String deep;

  Future<Map<String, dynamic>> change(
    String method,
    String path, [
    Object? body = const <String, Object?>{},
  ]) async {
    final response = await service.call(method, path, body);
    expect(response.statusCode, 200, reason: response.body);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<Campaign>> campaigns() async => [
    for (final campaign
        in (await service.served('/campaigns'))['campaigns'] as List)
      Campaign.fromJson(campaign as Map<String, dynamic>),
  ];

  Future<RepoWins> listOf(String repo) async => (await campaigns())
      .firstWhere((campaign) => campaign.id == deep)
      .lists
      .singleWhere((list) => list.repo == repo);

  setUp(() async {
    service = await FeedbackServiceProcess.start();
    deep = (await campaigns()).first.id;
  });
  tearDown(() => service.stop());

  Future<void> run(String dueAt, [Map<String, String> heads = _heads]) =>
      change('POST', '/campaigns/$deep/run', {'dueAt': dueAt, 'heads': heads});

  Future<void> clear([String? reason]) =>
      change('PUT', '/campaigns/clearance', {'reason': reason});

  Future<String?> nextId() async =>
      ((await service.served('/next'))['feedback'] as Map?)?['id'] as String?;

  Map<String, Object?> win(String title, {String? id}) => {
    'id': ?id,
    'title': title,
    'why': 'Callers run 4 steps in order',
    'design': winDesignSample(),
  };

  Future<String> updateOf(String repo) async =>
      (await listOf(repo)).updateItemId!;

  Future<int> reportStatus(String itemId, List<Object?> wins) async =>
      (await service.call('POST', '/feedback/$itemId/wins', {
        'wins': wins,
      })).statusCode;

  /// As the session on the update of [repo] does it.
  Future<void> update(String repo, List<Object?> wins) async {
    final String itemId = await updateOf(repo);
    await change('POST', '/feedback/$itemId/start', {'claudeSession': 'aaaa'});
    await change('POST', '/feedback/$itemId/wins', {'wins': wins});
    await change('POST', '/feedback/$itemId/resolve', {'resolution': 'Done.'});
  }

  Future<List<Map<String, dynamic>>> filedItems() async => [
    for (final item in await service.listed('?status=all'))
      if (item['campaignRepo'] == null) item,
  ];

  Future<String> file(Map<String, Object?> body) async {
    final String id = randomId();
    await change('POST', '/campaigns/$deep/file', {
      'id': id,
      'repo': 'workouts',
      ...body,
    });
    return id;
  }

  test(
    'both campaigns the user asked for are there, every day, for every repo',
    () async {
      await change('PUT', '/campaigns/repos', {'repos': _heads.keys.toList()});
      final [Campaign deepInterfaces, Campaign backlog] = await campaigns();
      expect(deepInterfaces.caption, 'Every day at 6:00 · 2 repos');
      expect(backlog.name, 'Product backlog');
      expect(backlog.words, startsWith('Groom the product backlog'));
      expect(backlog.lists, hasLength(2));
    },
  );

  test('a run files one item for each repo, once for each time it is due, and '
      'skips a repo with nothing new', () async {
    await run('2027-01-01T12:00:00Z');
    await run('2027-01-01T12:00:00Z');
    expect(await service.listed(), hasLength(2));

    await update('workouts', [win('One RestTimer')]);
    await run('2027-01-02T12:00:00Z');
    expect((await listOf('workouts')).update, isNull, reason: 'same commit');
    expect(await service.listed(), hasLength(1), reason: 'infra still waits');

    await run('2027-01-03T12:00:00Z', {..._heads, 'workouts': 'w2'});
    expect((await listOf('workouts')).update, WinListUpdate.waiting);
  });

  test(
    'updates wait for room, come after all feedback, and go one at a time',
    () async {
      await run('2027-01-01T12:00:00Z');
      expect(await nextId(), isNull, reason: 'nothing has said there is room');
      await clear('Claude is 60% through its 5 hours.');
      expect(await nextId(), isNull);
      expect((await campaigns()).first.holdReason, contains('60%'));

      await clear();
      final String mine = randomId();
      await service.send(mine);
      expect(await nextId(), mine);
      await change('POST', '/feedback/$mine/resolve', {'resolution': 'Done.'});
      final String first = (await nextId())!;
      await change('POST', '/feedback/$first/start', {'claudeSession': 'aaaa'});
      expect(await nextId(), isNull, reason: 'one list at a time');
    },
  );

  test('an update that waits says its place among the updates, and what really '
      'holds it', () async {
    Future<List<UpdateTurn>> turns() async => [
      for (final item in await service.listed())
        if (item['updateTurn'] case final Map<String, dynamic> turn)
          UpdateTurn.fromJson(turn),
    ];
    Future<Set<String>> reasons() async => {
      for (final turn in await turns()) turn.reason,
    };
    await run('2027-01-01T12:00:00Z');
    const held = 'Claude is 60% through its 5 hours.';
    await clear(held);
    expect([
      for (final turn in await turns()) turn.caption,
    ], unorderedEquals(['1st of 2 updates', '2nd of 2 updates']));
    expect(await reasons(), {held}, reason: 'in the words it was given');
    expect(
      (await service.item((await updateOf('infra'))))['queuePosition'],
      isNull,
      reason: 'no session is coming',
    );

    await clear();
    expect(await reasons(), {
      'It starts next.',
      'Updates start one at a time.',
    });
    final String mine = randomId();
    await service.send(mine);
    expect(await reasons(), {contains('Your own feedback')});
    expect((await service.item(mine))['updateTurn'], isNull);
    await change('POST', '/feedback/$mine/resolve', {'resolution': 'Done.'});

    final String next = (await nextId())!;
    await change('POST', '/feedback/$next/start', {'claudeSession': 'aaaa'});
    await clear(held);
    final UpdateTurn left = (await turns()).single;
    expect((left.place, left.waitingCount), (1, 1));
    expect(left.reason, contains('already at work'));
  });

  test('an update must report, and may not ship', () async {
    await run('2027-01-01T12:00:00Z');
    final String itemId = await updateOf('workouts');
    await change('POST', '/feedback/$itemId/start', {'claudeSession': 'aaaa'});
    final ship = await service.call('POST', '/feedback/$itemId/ship', {
      'apps': ['workouts'],
      'resolution': 'Done.',
    });
    expect(ship.statusCode, 409);
    final early = await service.call('POST', '/feedback/$itemId/resolve', {
      'resolution': 'Done.',
    });
    expect(early.statusCode, 409);
    expect(early.body, contains('report_wins'));
    expect(await reportStatus(itemId, []), 200, reason: 'none is an answer');
  });

  test(
    'a design that cannot be drawn, and an eleventh win, are refused',
    () async {
      await run('2027-01-01T12:00:00Z');
      final String itemId = await updateOf('workouts');
      final Map<String, Object?> design = winDesignSample();
      final broken = {
        ...design,
        'today': {
          ...design['today']! as Map<String, Object?>,
          'diagram': {
            'kind': 'class',
            'classes': [
              {'name': 'Countdown'},
            ],
            'relations': [
              {'from': 'Countdown', 'to': 'Nobody', 'kind': 'association'},
            ],
          },
        },
      };
      expect(
        await reportStatus(itemId, [
          {...win('One RestTimer'), 'design': broken},
        ]),
        400,
      );
      expect(
        await reportStatus(itemId, [
          for (var number = 0; number < 11; number++) win('Win $number'),
        ]),
        400,
      );
      expect((await listOf('workouts')).open, isEmpty);
    },
  );

  test('the next list keeps what the user decided: a filed or taken off win is '
      'not taken back, and a win that stays keeps its id', () async {
    await run('2027-01-01T12:00:00Z');
    await update('workouts', [win('Filed'), win('Unwanted'), win('Stays')]);
    final [Win filed, Win unwanted, Win stays] = (await listOf('workouts'))
        .open;
    await file({
      'winIds': [filed.id],
    });
    await change('POST', '/campaigns/$deep/wins/${unwanted.id}/take-off', {
      'reason': 'Too risky',
    });

    await run('2027-01-02T12:00:00Z', {..._heads, 'workouts': 'w2'});
    final String itemId = await updateOf('workouts');
    expect(await reportStatus(itemId, [win('filed')]), 409);
    expect(await reportStatus(itemId, [win('unwanted ')]), 409);
    await update('workouts', [win('Fresh'), win('Stays')]);

    final RepoWins list = await listOf('workouts');
    expect(
      [for (final each in list.open) (each.title, each.isNew)],
      [('Fresh', true), ('Stays', false)],
    );
    expect(list.open.last.id, stays.id);
    expect(list.filed.single.filedState, FiledWinState.open);
    final served = Win.fromJson(
      await service.served('/campaigns/$deep/wins/${filed.id}'),
    );
    expect(served.design!.benefit, isNotEmpty, reason: 'its builder reads it');
  });

  test(
    'several are filed as one, one each, or by words about the list',
    () async {
      await run('2027-01-01T12:00:00Z');
      await update('workouts', [
        for (final name in 'ABCDE'.split('')) win(name),
      ]);
      final List<Win> open = (await listOf('workouts')).open;

      final String asOne = await file({
        'winIds': [open[0].id, open[1].id],
        'isOne': true,
        'words': 'Keep the sound.',
      });
      expect(
        (await service.item(asOne))['message'],
        allOf(contains('• A'), contains('• B'), endsWith('Keep the sound.')),
      );
      await file({
        'winIds': [open[2].id, open[3].id],
      });
      expect(await filedItems(), hasLength(3));

      final String byWords = await file({'words': 'The first, but smaller'});
      final item = await service.item(byWords);
      expect(item['message'], contains('1. E'));
      expect(item['app'], 'workouts');
      final RepoWins list = await listOf('workouts');
      expect(list.open.single.title, 'E');
      expect(list.filed, hasLength(4));

      final again = await service.call('POST', '/campaigns/$deep/file', {
        'id': randomId(),
        'repo': 'workouts',
        'winIds': [open[0].id],
      });
      expect(again.statusCode, 409, reason: 'filed already');
    },
  );

  test(
    'a session that ends or is stopped without a list leaves it as it was',
    () async {
      await run('2027-01-01T12:00:00Z');
      await update('workouts', [win('Stays')]);
      await run('2027-01-02T12:00:00Z', {..._heads, 'workouts': 'w2'});
      final String itemId = await updateOf('workouts');
      await change('POST', '/feedback/$itemId/start', {
        'claudeSession': 'bbbb',
      });
      await change('POST', '/feedback/$itemId/progress', {
        'step': 'Looking',
        'tokens': {
          'newInput': 1,
          'reread': Campaign.updateTokenCap,
          'written': 0,
        },
      });
      expect((await service.item(itemId))['stopRequestedAt'], isNotNull);
      await change('POST', '/feedback/$itemId/stopped');

      final RepoWins list = await listOf('workouts');
      expect(list.open.single.title, 'Stays');
      expect(list.problem, 'Stopped past 8M tokens');
      expect(list.update, isNull);
      await run('2027-01-03T12:00:00Z', {..._heads, 'workouts': 'w2'});
      expect((await listOf('workouts')).update, WinListUpdate.waiting);
    },
  );

  test('changing a campaign runs it at its next time, and turning it off or '
      'leaving a repo out drops the updates that wait', () async {
    await run('2027-01-01T12:00:00Z');
    Map<String, Object?> settings({
      bool isOn = true,
      List<String> leftOut = const [],
    }) => {
      'name': 'Deep interfaces',
      'words': 'The 10 biggest wins',
      'weekdays': [1],
      'minuteOfDay': 0,
      'leftOutRepos': leftOut,
      'isOn': isOn,
    };
    await change('PUT', '/campaigns/$deep', settings(leftOut: ['infra']));
    final Campaign changed = (await campaigns()).first;
    expect(changed.dueRun(DateTime.now()), isNull);
    expect([for (final list in changed.lists) list.repo], ['workouts']);
    expect(await service.listed(), hasLength(1));

    await change('PUT', '/campaigns/$deep', settings(isOn: false));
    expect(await service.listed(), isEmpty);
    await change('POST', '/campaigns/$deep/request-run');
    expect((await campaigns()).first.dueRun(DateTime.now()), isNotNull);

    await change('DELETE', '/campaigns/$deep');
    expect((await campaigns()).single.name, 'Product backlog');
  });
}
