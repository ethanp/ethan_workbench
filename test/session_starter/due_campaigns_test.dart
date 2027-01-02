import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/session_starter/session_starter.dart';

import '../support/fake_starter_steps.dart';
import '../support/feedback_service_process.dart';

void main() {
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
