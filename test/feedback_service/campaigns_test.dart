import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback_service/campaign.dart';

import '../support/feedback_service_process.dart';

const _campaign = '22222222-2222-4222-8222-222222222222';
const _mine = '11111111-1111-4111-8111-111111111111';

const _fix = {
  'kind': 'fix',
  'title': 'Link a failed deploy to its retry',
  'problem': 'Nothing says it was retried.',
  'task': 'find why a deploy failed',
  'effortNow': '9 actions',
  'effortAfter': '3 actions',
  'benefit': 'attention 2-5 min a week',
  'cost': 'low',
  'confidence': 'medium',
};

void main() {
  late FeedbackServiceProcess service;

  setUp(() async => service = await FeedbackServiceProcess.start());
  tearDown(() => service.stop());

  Future<Map<String, dynamic>> post(
    String path, [
    Object? body,
    String method = 'POST',
  ]) async {
    final response = await service.call(method, path, body);
    expect(response.statusCode, 200, reason: response.body);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Campaign> commission() async => Campaign.fromJson(
    await post('/campaigns/$_campaign', {
      'objective': 'Make a failed deploy easy to diagnose',
      'app': 'workbench',
    }, 'PUT'),
  );

  Future<void> clear([String? reason]) =>
      post('/campaigns/clearance', {'reason': reason}, 'PUT');

  Future<String?> nextId() async =>
      ((await service.served('/next'))['feedback'] as Map?)?['id'] as String?;

  Future<Campaign> campaign() async =>
      Campaign.fromJson(await service.served('/campaigns/$_campaign'));

  test('its investigation waits for room, and for my own feedback', () async {
    final Campaign commissioned = await commission();
    expect(await nextId(), isNull, reason: 'nothing has said there is room');

    await clear('Claude is 60% through its 5 hours.');
    expect(await nextId(), isNull);
    expect((await campaign()).holdReason, startsWith('Claude is 60%'));

    await clear();
    expect(await nextId(), commissioned.itemId);

    await service.send(_mine);
    expect(await nextId(), _mine);
    expect((await service.item(commissioned.itemId))['ownSession'], true);
  });

  test('it changes no code, and its result says what it found', () async {
    final String itemId = (await commission()).itemId;
    await post('/feedback/$itemId/start', {'claudeSession': 's-1'});

    final shipped = await service.call('POST', '/feedback/$itemId/ship', {
      'apps': ['workbench'],
      'resolution': 'Fixed it.',
      'changeSummary': 'Fixed it.',
    });
    expect(shipped.statusCode, 409);

    final unnamed = await service.call(
      'PUT',
      '/campaigns/$_campaign/opportunities',
      {
        'opportunities': [
          {..._fix}..remove('task'),
        ],
      },
    );
    expect(unnamed.statusCode, 400);

    await post('/campaigns/$_campaign/opportunities', {
      'opportunities': [
        _fix,
        {
          ..._fix,
          'kind': 'designQuestion',
          'title': 'Where to look first?',
          'serves': 'one verdict',
          'strains': 'the project list as home',
        },
      ],
    }, 'PUT');
    await post('/feedback/$itemId/resolve', {
      'resolution': 'Found two.',
      'changeSummary': 'Found two.',
    });

    final Campaign done = await campaign();
    expect(done.state, CampaignState.done);
    expect(done.opportunities.first.kind, OpportunityKind.designQuestion);
    expect(
      (await service.item(itemId))['changeSummary'],
      '2 opportunities: Make a failed deploy easy to diagnose',
    );
  });

  test('what I decide holds, and filing twice files once', () async {
    await commission();
    Future<Campaign> report() async => Campaign.fromJson(
      await post('/campaigns/$_campaign/opportunities', {
        'opportunities': [_fix],
      }, 'PUT'),
    );
    final String opportunityId = (await report()).opportunities.single.id;
    final String path = '/campaigns/$_campaign/opportunities/$opportunityId';

    await post('$path/file');
    await post('$path/file');
    final Opportunity filed = (await report()).opportunities.single;

    expect(filed.id, opportunityId);
    final items = await service.listed();
    expect(items, hasLength(2));
    final Map<String, dynamic> mine = items.singleWhere(
      (item) => item['id'] == filed.filedItemId,
    );
    expect(mine['message'], contains('Link a failed deploy'));
  });

  test('stopped, its item is dropped once no session is on it', () async {
    final String itemId = (await commission()).itemId;
    await post('/feedback/$itemId/start', {'claudeSession': 's-1'});

    await post('/campaigns/$_campaign/stop');
    expect((await service.item(itemId))['stopRequestedAt'], isNotNull);

    await post('/feedback/$itemId/stopped');
    expect((await service.item(itemId))['status'], 'resolved');
    expect((await campaign()).state, CampaignState.stopped);
  });

  test(
    'a session past the token cap is stopped and the campaign paused',
    () async {
      final String itemId = (await commission()).itemId;
      await post('/feedback/$itemId/start', {'claudeSession': 's-1'});

      await post('/feedback/$itemId/progress', {
        'step': 'Reading',
        'tokens': {'reread': campaignStepTokenCap, 'newInput': 1, 'written': 0},
      });

      expect((await service.item(itemId))['stopRequestedAt'], isNotNull);
      expect((await campaign()).state, CampaignState.paused);
      expect((await campaign()).holdReason, contains('token cap'));
    },
  );
}
