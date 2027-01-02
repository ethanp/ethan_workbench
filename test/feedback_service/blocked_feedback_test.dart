import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../support/feedback_service_process.dart';

const _waiting = '11111111-1111-4111-8111-111111111111';
const _blocker = '22222222-2222-4222-8222-222222222222';
const _third = '33333333-3333-4333-8333-333333333333';

void main() {
  late FeedbackServiceProcess service;

  setUp(() async {
    service = await FeedbackServiceProcess.start();
    await service.send(_waiting);
    await service.send(_blocker, {'sentAt': '2026-12-24T19:00:00Z'});
    await service.send(_third, {'sentAt': '2026-12-24T20:00:00Z'});
  });
  tearDown(() => service.stop());

  Future<void> post(
    String id,
    String action, [
    Map<String, Object?> body = const {},
  ]) async {
    final response = await service.call('POST', '/feedback/$id/$action', body);
    expect(response.statusCode, 200, reason: response.body);
  }

  Future<String> refusal(
    String id,
    String action, [
    Map<String, Object?> body = const {},
  ]) async {
    final response = await service.call('POST', '/feedback/$id/$action', body);
    expect(response.statusCode, 409, reason: response.body);
    return (jsonDecode(response.body) as Map)['error'] as String;
  }

  Future<void> block(String id, String onId) =>
      post(id, 'block', {'onId': onId, 'reason': 'Needs that first'});

  Future<Object?> statusOf(String id) async =>
      (await service.item(id))['status'];

  Future<Object?> next() async =>
      ((await service.served('/next'))['feedback'] as Map?)?['id'];

  Future<void> resolve(String id, {bool isDropped = false}) =>
      post(id, 'resolve', {'resolution': 'Done.', 'isDropped': isDropped});

  Future<Object?> turnOf(String id) async =>
      (await service.item(id))['queuePosition'];

  test('what waits is served its turn, oldest first, and what is blocked '
      'has none', () async {
    expect(
      [await turnOf(_waiting), await turnOf(_blocker), await turnOf(_third)],
      [0, 1, 2],
    );

    await block(_waiting, _blocker);

    expect(
      [await turnOf(_waiting), await turnOf(_blocker), await turnOf(_third)],
      [null, 0, 1],
    );
  });

  test(
    'a blocked item ends its session, holds no bay and is passed over',
    () async {
      await post(_waiting, 'start', {'claudeSession': 's-1111'});

      await block(_waiting, _blocker);

      final Map<String, dynamic> blocked = await service.item(_waiting);
      expect(blocked['status'], 'blocked');
      expect(blocked['blockedOn'], {
        'id': _blocker,
        'reason': 'Needs that first',
        'isAwaitingReview': false,
        'aheadCount': 0,
        'blockers': [
          {'id': _blocker, 'reason': 'Needs that first', 'isOpen': true},
        ],
      });
      expect(blocked['holdsBay'], isNull);
      expect(blocked['claudeSession'], isNull);
      // Its session held the shared checkout, and no longer holds the queue.
      expect(await next(), _blocker);
      expect(
        await refusal(_waiting, 'start'),
        contains('blocked on $_blocker'),
      );

      // That session's turn ending does not make it read as stopped.
      await post(_waiting, 'progress', {'step': 'Done', 'hasStopped': true});
      expect(await statusOf(_waiting), 'blocked');
    },
  );

  for (final bool isDropped in [false, true]) {
    test(
      'it waits for a session again once the other is '
      '${isDropped ? 'dropped' : 'resolved'}, and stays so if that reopens',
      () async {
        await block(_waiting, _blocker);

        await resolve(_blocker, isDropped: isDropped);

        expect(await statusOf(_waiting), 'waiting');
        expect((await service.item(_waiting))['blockedOn'], isNull);
        expect(await next(), _waiting);
        await service.call('PUT', '/feedback/$_blocker/follow-ups/$_third', {
          'text': 'Once more',
          'sentAt': '2026-12-25T10:00:00Z',
        });
        expect(await statusOf(_blocker), 'waiting');
        expect(await statusOf(_waiting), 'waiting');
      },
    );
  }

  test('an item blocked on two waits until both are resolved', () async {
    await block(_waiting, _blocker);
    await post(_waiting, 'block', {'onId': _third, 'reason': 'And that'});

    await resolve(_blocker);

    expect(await statusOf(_waiting), 'blocked');
    expect((await service.item(_waiting))['blockedOn'], {
      'id': _third,
      'reason': 'And that',
      'isAwaitingReview': false,
      'aheadCount': 0,
      'blockers': [
        {'id': _blocker, 'reason': 'Needs that first', 'isOpen': false},
        {'id': _third, 'reason': 'And that', 'isOpen': true},
      ],
    });
    // Reopened, the resolved one does not hold it again.
    await service.call('PUT', '/feedback/$_blocker/follow-ups/$_third', {
      'text': 'Once more',
      'sentAt': '2026-12-25T10:00:00Z',
    });
    expect(await refusal(_waiting, 'start'), contains('blocked on $_third'));

    await resolve(_third, isDropped: true);

    expect(await statusOf(_waiting), 'waiting');
    expect((await service.item(_waiting))['blockedOn'], isNull);
  });

  test('one blocker can be taken away, or all of them', () async {
    Future<Object?> blockerIds() async => [
      for (final blocker
          in ((await service.item(_waiting))['blockedOn'] as Map)['blockers']
              as List)
        (blocker as Map)['id'],
    ];
    await block(_waiting, _blocker);
    await block(_waiting, _third);
    await block(_waiting, _blocker);
    expect(await blockerIds(), [_third, _blocker]);

    await post(_waiting, 'unblock', {'onId': _third});
    expect(await blockerIds(), [_blocker]);
    expect(
      await refusal(_waiting, 'unblock', {'onId': _third}),
      contains('not blocked on'),
    );
    await block(_waiting, _third);
    await post(_waiting, 'unblock');

    expect(await statusOf(_waiting), 'waiting');
    expect(await refusal(_waiting, 'unblock'), contains('not blocked'));
  });

  test('a cycle through a later blocker is refused', () async {
    const fourth = '44444444-4444-4444-8444-444444444444';
    await service.send(fourth, {'sentAt': '2026-12-24T21:00:00Z'});
    await block(_waiting, _blocker);
    await block(_waiting, _third);
    await block(_third, fourth);

    expect(
      await refusal(fourth, 'block', {'onId': _waiting, 'reason': 'x'}),
      contains('itself'),
    );
  });

  test('one the user had stopped goes on by itself once unblocked', () async {
    await post(_waiting, 'start', {'claudeSession': 's-1111'});
    await post(_waiting, 'stop');
    await post(_waiting, 'stopped');
    expect(await statusOf(_waiting), 'stopped');

    await block(_waiting, _blocker);
    await post(_waiting, 'unblock');

    expect(await statusOf(_waiting), 'waiting');
  });

  test('a block that would never lift is refused', () async {
    expect(
      await refusal(_waiting, 'block', {'onId': _waiting, 'reason': 'x'}),
      contains('itself'),
    );
    await block(_waiting, _blocker);
    await block(_blocker, _third);
    expect(
      await refusal(_third, 'block', {'onId': _waiting, 'reason': 'x'}),
      contains('itself'),
    );
    expect(
      await refusal(_third, 'block', {'onId': 'gone', 'reason': 'x'}),
      contains('no item'),
    );
    await resolve(_third);
    expect(
      await refusal(_blocker, 'block', {'onId': _third, 'reason': 'x'}),
      contains('resolved already'),
    );
  });

  test('the user cannot block what a session is at work on', () async {
    await post(_waiting, 'start', {'claudeSession': 's-1111'});

    expect(
      await refusal(_waiting, 'block', {
        'onId': _blocker,
        'reason': 'x',
        'byUser': true,
      }),
      contains('stop it first'),
    );
    expect(await statusOf(_waiting), 'working');
  });

  test('a blocked item takes no part in joint work', () async {
    await block(_waiting, _blocker);

    expect(
      await refusal(_waiting, 'join', {'withId': _third}),
      contains('unblock'),
    );
    expect(
      await refusal(_third, 'join', {'withId': _waiting}),
      contains('blocked'),
    );
  });

  group('filed blocked', () {
    const filedLate = '55555555-5555-4555-8555-555555555555';
    Future<int> file(Object? blockedOn) async =>
        (await service.call('PUT', '/feedback/$filedLate', {
          'app': 'workouts',
          'message': 'Step two',
          'sentAt': '2026-12-24T17:00:00Z',
          'platform': 'MCP',
          'blockedOn': blockedOn,
        })).statusCode;
    Map<String, String> on(String id, [String reason = 'Needs it']) => {
      'onId': id,
      'reason': reason,
    };

    test('on one item, it takes its turn once that is resolved', () async {
      expect(await file([on(_blocker)]), 200);

      expect(await statusOf(filedLate), 'blocked');
      // It was sent first, so it would be next were it not blocked.
      expect(await next(), _waiting);

      await resolve(_blocker);

      expect(await statusOf(filedLate), 'waiting');
      expect(await next(), filedLate);
      // A sender that missed the reply sends it again.
      expect(await file([on(_blocker)]), 200);
      expect(await statusOf(filedLate), 'waiting');
    });

    test('on several, it waits until all are resolved', () async {
      await file([on(_blocker), on(_third, 'And that'), on(_blocker, 'Last')]);

      expect(
        ((await service.item(filedLate))['blockedOn'] as Map)['blockers'],
        [
          {'id': _blocker, 'reason': 'Last', 'isOpen': true},
          {'id': _third, 'reason': 'And that', 'isOpen': true},
        ],
      );
      await resolve(_third);
      expect(await statusOf(filedLate), 'blocked');
      await resolve(_blocker);
      expect(await statusOf(filedLate), 'waiting');
    });

    test('a refused block files nothing', () async {
      await resolve(_third);
      for (final (Object blockedOn, int status) in [
        ([on(_blocker), on('gone')], 409),
        ([on(_blocker), on(_third)], 409),
        ([on(filedLate)], 409),
        ([on(_blocker, ' ')], 400),
        ([_blocker], 400),
        (_blocker, 400),
      ]) {
        expect(await file(blockedOn), status, reason: '$blockedOn');
        expect(
          (await service.call('GET', '/feedback/$filedLate')).statusCode,
          404,
        );
      }
    });

    test('while its blocker is being resolved, it is never left waiting for a '
        'resolved item', () async {
      final (int filed, _) = await (
        file([on(_blocker)]),
        resolve(_blocker),
      ).wait;

      if (filed == 409) return;
      expect(await statusOf(filedLate), 'waiting');
    });
  });
}
