import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback_service/random_id.dart';
import 'package:workbench/session_bays/bay_hold.dart';
import 'package:workbench/session_starter/session_starter.dart';

import '../support/fake_starter_steps.dart';
import '../support/feedback_service_process.dart';

/// Runs [whenAsked] each time the limits are asked about, which is after the bays
/// were found empty.
class _BaysFillingSteps() extends FakeStarterSteps {
  Future<void> Function()? whenAsked;

  @override
  Future<String?> campaignHoldReason() async {
    await whenAsked?.call();
    return super.campaignHoldReason();
  }
}

void main() {
  group('with updates waiting', () {
    late FeedbackServiceProcess service;
    late _BaysFillingSteps steps;

    setUp(() async {
      service = await FeedbackServiceProcess.start();
      steps = _BaysFillingSteps()..heads = {'infra': 'i1', 'workouts': 'w1'};
    });
    tearDown(() => service.stop());

    Future<String?> pass() async => (await SessionStarter(
      feedbackService: service.client,
      steps: steps,
      log: (_) {},
    ).startNext())?.feedbackId;

    Future<String> takeBay(String claudeSession) async {
      final String id = randomId();
      await service.send(id);
      await service.call('POST', '/feedback/$id/start', {
        'claudeSession': claudeSession,
      });
      return id;
    }

    Future<List<Map<String, dynamic>>> updates() async => [
      for (final item in await service.listed())
        if (item['campaignRepo'] != null) item,
    ];

    Future<Set<String>> reasons() async => {
      for (final update in await updates())
        if (update['updateTurn'] case final Map<String, dynamic> turn)
          turn['reason'] as String,
    };

    test('one bay in use holds them, also one marked urgent, and stops no '
        'session', () async {
      final String mine = await takeBay('cccc3333');
      expect(await pass(), isNull);
      expect(await reasons(), {'1 bay is in use.'});

      final String urgent = (await updates()).first['id'] as String;
      await service.call('POST', '/feedback/$urgent/urgent', {'urgent': true});
      expect(await pass(), isNull);
      expect(steps.stopped, isEmpty);

      await service.call('POST', '/feedback/$mine/resolve', {
        'resolution': 'Done.',
      });
      expect(await pass(), urgent);
    });

    test('a bay kept while the factory ships is not empty', () async {
      steps.shippingHolds = BayHold.whileShipping(
        isTrainRunning: true,
        deployingProjectName: null,
      );
      expect(await pass(), isNull);
      expect(await reasons(), {'A bay is held for the release train.'});
      steps.shippingHolds = const [];
      expect(await pass(), isNotNull);
    });

    test('a bay that fills after they were cleared still holds them, and new '
        'feedback goes beside one at work', () async {
      steps.whenAsked = () async {
        steps.whenAsked = null;
        await takeBay('cccc3333');
      };
      expect(await pass(), isNull);
      expect(steps.started, isEmpty);

      for (final item in await service.listed()) {
        if (item['campaignRepo'] != null) continue;
        await service.call('POST', '/feedback/${item['id']}/resolve', {
          'resolution': 'Done.',
        });
      }
      expect(await pass(), isNotNull);
      final String mine = randomId();
      await service.send(mine, {'ownSession': true});
      expect(await pass(), mine);
      expect(steps.stopped, isEmpty);
    });
  });

  test('a pass files the updates that are due at the commits the repos are at, '
      'then starts a session once there is room', () async {
    final FeedbackServiceProcess service = await FeedbackServiceProcess.start();
    addTearDown(service.stop);
    final steps = FakeStarterSteps()
      ..heads = {'infra': 'i1', 'workouts': 'w1'}
      ..campaignHold = 'Claude is 60% through its 5 hours.';
    Future<String?> pass() async => (await SessionStarter(
      feedbackService: service.client,
      steps: steps,
      log: (_) {},
    ).startNext())?.feedbackId;

    expect(await pass(), isNull);
    final List<Map<String, dynamic>> waiting = await service.listed();
    expect(waiting, hasLength(4), reason: 'two campaigns of two repos');
    expect(
      waiting.map((item) => item['campaignRepo']),
      unorderedEquals(['infra', 'infra', 'workouts', 'workouts']),
    );

    steps.campaignHold = null;
    expect(await pass(), isNotNull);
    expect(await service.listed(), hasLength(4), reason: 'it ran already');
    expect(await pass(), isNull, reason: 'one list at a time');
  });
}
