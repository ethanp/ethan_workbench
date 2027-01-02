import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/agents/agent_progress.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/feedback_session_plans.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/session_progress.dart';
import 'package:workbench/session_starter/served_feedback.dart';

import 'support/feedback_service_process.dart';

const _lead = '33fa87e3-0000-4000-8000-000000000000';
const _joined = '47f9f7fd-0000-4000-8000-000000000000';
const _session = '3d45fd6a-0000-4000-8000-000000000000';

AgentWork _agent(
  String sessionId,
  String name, {
  AgentProgress progress = const AgentProgress(),
}) => AgentWork(
  sessionId: sessionId,
  name: name,
  state: AgentState.working,
  changedFiles: const [],
  progress: progress,
);

void main() {
  late FeedbackServiceProcess service;
  late FeedbackSessionPlans plans;

  Future<List<AgentProgress>> progressOf(List<AgentWork> agents) async => [
    for (final agent in plans.addTo(agents, await plans.read())) agent.progress,
  ];

  Future<void> report(Map<String, Object?> plan) async => expect(
    (await service.call('POST', '/feedback/$_lead/plan', plan)).statusCode,
    200,
  );

  setUp(() async {
    service = await FeedbackServiceProcess.start();
    plans = FeedbackSessionPlans(
      fetchOpenFeedback: () async => [
        for (final feedback in await service.listed('?status=open'))
          ServedFeedback(feedback),
      ],
    );
    await service.send(_lead);
    await service.send(_joined);
    await service.call('POST', '/feedback/$_lead/start', {
      'claudeSession': _session.substring(0, 8),
      'isIsolated': true,
    });
    await service.call('POST', '/feedback/$_joined/join', {'withId': _lead});
    await report({
      'steps': [
        'Read both',
        {'title': 'Start updates when idle', 'item': _joined},
        'Ship both',
      ],
      'done': 0,
      'summary': 'Updates wait for an idle Mac.',
    });
  });
  tearDown(() => service.stop());

  test('a plan sent once follows each update that says only what is done, and '
      'is the one on its page in Feedback', () async {
    final AgentWork agent = _agent(_session, 'Feedback 33fa87e3');
    expect((await progressOf([agent])).single.doneStepCount, 0);

    await report({'done': 2});
    final AgentProgress shown = AgentProgress.fromJson(
      (await progressOf([agent])).single.toJson(),
    );
    expect(
      shown.planCaption(isFinished: false),
      '2 of 3 done · Now: Ship both',
    );
    expect(shown.plan.map((step) => step.item), [null, _joined, null]);

    List<Object?> asShown(List<PlanStep> plan) => [
      for (final step in plan) step.toJson(),
    ];
    final ReceivedFeedback onItsPage = ReceivedFeedback.fromJson(
      await service.item(_lead),
    );
    expect(asShown(shown.plan), asShown(onItsPage.progress!.plan));
  });

  test(
    'belongs to the session at work on it, whatever that is called',
    () async {
      const checklist = AgentProgress(plan: [PlanStep(title: 'Its own')]);
      final List<AgentProgress> shown = await progressOf([
        _agent(_session, 'Updates when idle'),
        // An earlier session on the same item, and one on something else.
        _agent('eeeeeeee-0000-4000-8000-000000000000', 'Feedback 33fa87e3'),
        _agent(
          'ffffffff-0000-4000-8000-000000000000',
          'Redesign accounts',
          progress: checklist,
        ),
      ]);
      expect(shown.map((progress) => progress.plan.length), [3, 0, 1]);
    },
  );

  test('is left out while the service is out of reach', () async {
    await service.whileUnreachable(() async {
      final AgentProgress shown = (await progressOf([
        _agent(_session, 'Feedback 33fa87e3'),
      ])).single;
      expect(shown.plan, isEmpty);
      return null;
    });
  });
}
