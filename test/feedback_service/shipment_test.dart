import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../support/feedback_service_process.dart';

const _shipment = {
  'apps': ['workbench'],
  'resolution': 'Fixed it.',
  'changeSummary': 'Fixed it.',
};

const _id = '11111111-1111-4111-8111-111111111111';

void main() {
  late FeedbackServiceProcess service;

  setUp(() async {
    service = await FeedbackServiceProcess.start();
    await service.send(_id);
    await service.call('POST', '/feedback/$_id/start', {
      'claudeSession': 's-1111',
      'isIsolated': true,
    });
  });
  tearDown(() => service.stop());

  Future<Map<String, dynamic>> served() => service.item(_id);

  Future<void> post(String action, Map<String, Object?> body) async {
    final response = await service.call('POST', '/feedback/$_id/$action', body);
    expect(response.statusCode, 200, reason: response.body);
  }

  Future<String> refusal(String action, Map<String, Object?> body) async {
    final response = await service.call('POST', '/feedback/$_id/$action', body);
    expect(response.statusCode, 412, reason: response.body);
    return (jsonDecode(response.body) as Map)['error'] as String;
  }

  Future<String> shipped() async {
    await post('ship', _shipment);
    return (await served())['shipment']['id'] as String;
  }

  test('shipping frees the bay and leaves the item to the factory until it resolves', () async {
    expect((await served())['holdsBay'], true);

    final String shipmentId = await shipped();
    final Map<String, dynamic> left = await served();
    expect(left['status'], 'working');
    expect(left['holdsBay'], isNull);
    expect(left['claudeSession'], isNull);
    expect(left['shipment']['apps'], ['workbench']);
    expect((await service.served('/next'))['feedback'], isNull);

    await post('landed', {
      'shipmentId': shipmentId,
      'outcome': {
        'isShipped': true,
        'message': 'On main',
        'jobIds': ['job'],
      },
    });
    expect((await served())['shipment']['landed']['jobIds'], ['job']);

    await post('resolve', {
      'shipmentId': shipmentId,
      'resolution': _shipment['resolution'],
      'changeSummary': _shipment['changeSummary'],
    });
    expect((await served())['status'], 'resolved');
    expect((await served())['shipment'], isNull);
  });

  test(
    'what the factory cannot finish waits for another session, with the reason',
    () async {
      final String shipmentId = await shipped();
      await post('send-back', {
        'shipmentId': shipmentId,
        'reason': 'Not shipped: the tests fail.',
        'cause': 'Workbench tests failed',
      });
      final Map<String, dynamic> sentBack = await served();
      expect(sentBack['status'], 'waiting');
      expect(sentBack['shipment'], isNull);
      expect(sentBack['sentBack'], {
        'cause': 'Workbench tests failed',
        'reason': 'Not shipped: the tests fail.',
      });
      expect(
        (sentBack['conversation'] as List).last['text'],
        'Not shipped: the tests fail.',
      );
      expect((await service.served('/next'))['feedback']['id'], _id);
      expect(
        await refusal('send-back', {
          'shipmentId': shipmentId,
          'reason': 'again',
        }),
        contains('does not have it'),
      );
    },
  );

  test('a finisher of an earlier ship can neither resolve nor send back the newer one', () async {
    final String earlier = await shipped();
    final String newer = await shipped();
    expect(newer, isNot(earlier));

    for (final MapEntry(key: action, value: body) in {
      'landed': {
        'outcome': {'message': 'On main'},
      },
      'send-back': {'reason': 'late'},
      'stalled': {'reason': 'late'},
      'resolve': {'resolution': 'late'},
    }.entries) {
      expect(
        await refusal(action, {'shipmentId': earlier, ...body}),
        contains('newer ship'),
      );
    }
    expect((await served())['shipment']['id'], newer);

    await post('send-back', {'shipmentId': newer, 'reason': 'Tests fail.'});
    expect(
      await refusal('resolve', {'shipmentId': newer, 'resolution': 'late'}),
      contains('does not have it'),
    );
    expect((await served())['status'], 'waiting');
  });

  test('shipping resolved feedback reopens it as a new round', () async {
    final String first = await shipped();
    await post('resolve', {'shipmentId': first, 'resolution': 'First fix.'});

    await post('ship', {..._shipment, 'resolution': 'The tested fix.'});
    final Map<String, dynamic> reopened = await served();
    expect(reopened['status'], 'working');
    expect(reopened['shipment']['resolution'], 'The tested fix.');
    expect(
      (reopened['conversation'] as List).last['text'],
      contains('First fix'),
    );
    expect(
      await refusal('resolve', {'shipmentId': first, 'resolution': 'late'}),
      contains('newer ship'),
    );

    await post('resolve', {
      'shipmentId': reopened['shipment']['id'],
      'resolution': 'The tested fix.',
    });
    expect((await served())['resolution'], 'The tested fix.');
  });

  test('a shipment whose passes keep failing is shown as stuck', () async {
    final String shipmentId = await shipped();
    Future<void> stall() => post('stalled', {
      'shipmentId': shipmentId,
      'reason': 'The daemon is down.',
    });

    await stall();
    await stall();
    expect((await served())['stuckShipment'], isNull);

    await stall();
    final Map<String, dynamic> stuck = await served();
    expect(stuck['stuckShipment']['reason'], 'The daemon is down.');
    expect(stuck['shipment']['id'], shipmentId);
    expect(stuck['status'], 'working');
  });
}
