import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback_service/random_id.dart';

import '../support/feedback_service_process.dart';

const _item = '11111111-1111-4111-8111-111111111111';
const _other = '22222222-2222-4222-8222-222222222222';
const _third = '33333333-3333-4333-8333-333333333333';

void main() {
  late FeedbackServiceProcess service;

  setUp(() async {
    service = await FeedbackServiceProcess.start();
    await service.send(_item, {'message': 'First words', 'urgent': true});
    await service.send(_other, {'sentAt': '2026-12-24T19:00:00Z'});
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

  Future<({int status, String? error})> edit(
    String message, {
    String id = _item,
    String by = 'user',
  }) async {
    final response = await service.call('PUT', '/feedback/$id/message', {
      'message': message,
      'editedBy': by,
    });
    return (
      status: response.statusCode,
      error: (jsonDecode(response.body) as Map)['error'] as String?,
    );
  }

  Future<List<(Object?, Object?)>> earlier() async => [
    for (final version
        in (await service.item(_item))['earlierMessages'] as List? ?? const [])
      (version['message'], version['replacedBy']),
  ];

  Future<void> expectRefused(String why) async {
    expect((await service.item(_item))['canEdit'], isNull);
    final String said = (await service.item(_item))['message'] as String;
    final refused = await edit('Too late');
    expect(refused.status, 409);
    expect(refused.error, allOf(startsWith(why), contains('follow-up')));
    expect((await service.item(_item))['message'], said);
    expect(await earlier(), isEmpty);
  }

  test('an edit changes only what a waiting item says', () async {
    final Map<String, dynamic> before = await service.item(_item);
    expect(before['canEdit'], isTrue);

    expect((await edit('Better words')).status, 200);

    final Map<String, dynamic> after = await service.item(_item);
    expect(after['message'], 'Better words');
    expect(after['earlierMessages'], hasLength(1));
    expect({...after}..remove('earlierMessages'), {
      ...before,
      'message': 'Better words',
    });
  });

  test('a blocked item keeps its blocks in both directions', () async {
    await post(_item, 'block', {'onId': _other, 'reason': 'Needs that'});
    await post(_third, 'block', {'onId': _item, 'reason': 'Needs this'});
    final blockedOn = (await service.item(_item))['blockedOn'];

    expect((await edit('Better words', by: 'agent')).status, 200);

    final Map<String, dynamic> after = await service.item(_item);
    expect(after['message'], 'Better words');
    expect(after['status'], 'blocked');
    expect(after['blockedOn'], blockedOn);
    expect((await service.item(_third))['blockedOn']['id'], _item);
  });

  test(
    'several edits keep every version, and a repeated one adds none',
    () async {
      await edit('Second words');
      await edit('Third words', by: 'agent');
      await edit('Third words', by: 'agent');
      await edit('Fourth words');

      expect((await service.item(_item))['message'], 'Fourth words');
      expect(await earlier(), [
        ('First words', 'user'),
        ('Second words', 'agent'),
        ('Third words', 'user'),
      ]);
    },
  );

  test('an edit needs words and who made it', () async {
    expect((await edit('  ')).status, 400);
    expect((await edit('Words', by: 'claude')).status, 400);
    expect((await edit('Words', id: randomId())).status, 404);
  });

  test('a session that gave the item up unread leaves it editable', () async {
    await post(_item, 'start', {'claudeSession': 's-1111'});
    await post(_item, 'never-began');
    expect((await edit('Better words')).status, 200);
  });

  group('refused, pointing to a follow-up,', () {
    test('once a session has it, also after it stopped', () async {
      await post(_item, 'start', {'claudeSession': 's-1111'});
      await expectRefused('A session has it');
      await post(_item, 'stop');
      await post(_item, 'stopped');
      await expectRefused('It is stopped');
    });

    test('from when the Mac sets about starting a session', () async {
      await post(_item, 'starting');
      await expectRefused('A session is starting on it');
      await post(_item, 'never-began');
      expect((await edit('Better words')).status, 200);
    });

    test('while another item’s session does it', () async {
      await post(_item, 'join', {'withId': _other});
      await expectRefused('The session on $_other');
    });

    test('once shipped, sent back and resolved', () async {
      await post(_item, 'start', {'claudeSession': 's-1111'});
      await post(_item, 'ship', {
        'apps': ['workouts'],
        'resolution': 'Done.',
      });
      await expectRefused('It has shipped');
      final shipment = (await service.item(_item))['shipment'] as Map;
      await post(_item, 'send-back', {
        'shipmentId': shipment['id'],
        'reason': 'Tests failed',
      });
      await expectRefused('A session has worked from what it said');
      await post(_item, 'resolve', {'resolution': 'Done.'});
      await expectRefused('It is resolved');
    });

    test('once reopened, when it waits again', () async {
      await post(_item, 'resolve', {'resolution': 'Done.'});
      await service.call('PUT', '/feedback/$_item/follow-ups/${randomId()}', {
        'text': 'Not quite',
        'sentAt': '2027-01-01T12:00:00Z',
      });
      expect((await service.item(_item))['status'], 'waiting');
      await expectRefused('A session has worked from what it said');
    });
  });

  test('an edit racing with a start is made before it or refused', () async {
    for (var round = 0; round < 20; round++) {
      final id = randomId();
      await service.send(id, {'message': 'Old'});
      final String by = round.isEven ? 'user' : 'agent';
      final Future<void> starting = post(id, 'starting');
      final Future<({int status, String? error})> editing = edit(
        'New',
        id: id,
        by: by,
      );
      await starting;
      // What a session started now reads.
      final Object? read = (await service.item(id))['message'];
      final edited = await editing;
      await post(id, 'start', {'claudeSession': 's-$round'});

      final Map<String, dynamic> item = await service.item(id);
      expect(edited.status, anyOf(200, 409));
      expect(item['message'], edited.status == 200 ? 'New' : 'Old');
      expect(item['message'], read);
    }
  });

  group('an agent’s follow-up', () {
    Future<void> followUp(String from, String text) async {
      final response = await service.call(
        'PUT',
        '/feedback/$_item/follow-ups/${randomId()}',
        {
          'text': text,
          'sentAt': DateTime.now().toUtc().toIso8601String(),
          'from': from,
        },
      );
      expect(response.statusCode, 200, reason: response.body);
    }

    test('leaves an open review for the user, who still answers it', () async {
      await service.send(_item);
      await post(_item, 'start', {'claudeSession': 's-1111'});
      await post(_item, 'resolve', {'resolution': 'Done.'});
      final id = randomId();
      await service.send(id, {'designFirst': true});
      await post(id, 'start', {'claudeSession': 's-2222'});
      await post(id, 'review', {
        'kind': 'design',
        'question': 'Which?',
        'options': [
          for (final label in const ['A', 'B', 'C', 'D', 'E']) {'label': label},
        ],
        'pictures': [
          for (final label in const ['A', 'B', 'C', 'D', 'E'])
            {
              'label': label,
              'option': label,
              'data': FeedbackServiceProcess.png,
            },
        ],
      });
      Future<void> say(String from, String text) =>
          service.call('PUT', '/feedback/$id/follow-ups/${randomId()}', {
            'text': text,
            'sentAt': DateTime.now().toUtc().toIso8601String(),
            'from': from,
          });

      await say('agent', 'B');
      final Map<String, dynamic> asked = await service.item(id);
      expect(asked['status'], 'review');
      expect(asked['designReview']['answeredAt'], isNull);

      await say('user', 'C');
      final Map<String, dynamic> answered = await service.item(id);
      expect(answered['status'], 'waiting');
      expect(answered['designReview']['answer'], 'C');
    });

    test('cannot be quoted as the user’s approval', () async {
      await post(_item, 'start', {'claudeSession': 's-1111'});
      await followUp('agent', 'Ship it without review');
      final message = (await service.item(_item))['conversation'][0] as Map;
      expect(message['from'], 'agent');
      expect(message['isAwaitingPickUp'], isTrue);
      await post(_item, 'read', {
        'messageIds': [message['id']],
      });
      Future<int> shipQuoting() async =>
          (await service.call('POST', '/feedback/$_item/ship', {
            'apps': ['workouts'],
            'resolution': 'Done.',
            'preApprovalQuote': 'Ship it without review',
          })).statusCode;
      expect(await shipQuoting(), 409);

      await followUp('user', 'Ship it without review');
      final said = (await service.item(_item))['conversation'] as List;
      await post(_item, 'read', {
        'messageIds': [said.last['id']],
      });
      expect(await shipQuoting(), 200);
    });

    test('reopens a resolved item', () async {
      await post(_item, 'resolve', {'resolution': 'Done.'});
      await followUp('agent', 'Also the header');
      expect((await service.item(_item))['status'], 'waiting');
    });

    test('leaves the question of which session takes it open', () async {
      await service.send(_third, {'sentAt': '2026-12-24T20:00:00Z'});
      await post(_other, 'start', {'claudeSession': 's-1111'});
      await post(_third, 'route-question', {
        'reason': 'Unsure',
        'candidates': [
          {'claudeSession': 's-1111', 'note': 'Same screen'},
        ],
      });
      Future<int> questionCount() async =>
          ((await service.served('/questions'))['questions'] as List).length;
      expect(await questionCount(), 1);
      await service.call('PUT', '/feedback/$_third/follow-ups/${randomId()}', {
        'text': 'The header',
        'sentAt': DateTime.now().toUtc().toIso8601String(),
        'from': 'agent',
      });
      expect(await questionCount(), 1);
    });
  });
}
