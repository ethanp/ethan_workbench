import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/plans/implementation_plan.dart';
import 'package:workbench/plans/implementation_plan_store.dart';

void main() {
  late Directory directory;
  late ImplementationPlanStore store;
  late Map<String, dynamic> seed;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('implementation-plans');
    store = ImplementationPlanStore(() async => directory);
    seed = jsonDecode(
      await File('docs/product/DEPLOY_ITERATION_WORKFLOW.json').readAsString(),
    ) as Map<String, dynamic>;
  });

  tearDown(() => directory.delete(recursive: true));

  Map<String, dynamic> event(
    String action,
    int revision, {
    String assignment = 'A',
    Map<String, Object?> fields = const {},
  }) => {
    'eventId': '$action-$revision',
    'planId': 'deploy-iteration',
    'expectedRevision': revision,
    'assignmentId': assignment,
    'action': action,
    ...fields,
  };

  const start = {'owner': 'Codex', 'sessionId': 'session-1', 'revision': 'abc'};

  test(
    'records evidence, survives reopen and makes a dependent ready',
    () async {
      await store.apply(seed);
      await expectLater(
        store.apply(event('start', 1, assignment: 'B', fields: start)),
        throwsA(isA<PlanConflict>()),
      );
      await store.apply(event('start', 1, fields: start));
      await store.apply(event('start', 2, assignment: 'G', fields: start));
      await store.apply(
        event(
          'submit',
          3,
          fields: {'revision': 'def', 'reportedTests': 'Checks passed locally'},
        ),
      );
      final acceptance = event(
        'accept',
        4,
        fields: {'verifiedTests': '33 tests'},
      );
      await store.apply(acceptance);
      store = ImplementationPlanStore(() async => directory);
      await store.apply(acceptance);
      await store.apply(
        event('linkDeploy', 5, fields: {'deployJobId': 'job-1'}),
      );

      final plan = (await store.list()).single;
      final assignment = plan.assignments.firstWhere((item) => item.id == 'A');
      final dependent = plan.assignments.firstWhere((item) => item.id == 'B');
      expect(plan.revision, 6);
      expect(assignment.state, AssignmentState.accepted);
      expect(assignment.reportedTests, 'Checks passed locally');
      expect(assignment.verifiedTests, '33 tests');
      expect(assignment.deployJobIds, ['job-1']);
      expect(dependent.state, AssignmentState.pending);
      expect(plan.outstandingPrerequisites(dependent), isEmpty);
    },
  );

  test('rejects conflicting revisions and changed retries', () async {
    await store.apply(seed);
    await store.apply(seed);
    await expectLater(
      store.apply({...seed, 'title': 'different'}),
      throwsA(isA<PlanConflict>()),
    );
    final first = store.apply(event('start', 1, fields: start));
    final stale = store.apply(
      event(
        'start',
        1,
        assignment: 'G',
        fields: {...start, 'eventId': 'other-start'},
      ),
    );
    await expectLater(stale, throwsA(isA<PlanConflict>()));
    await first;
    expect((await store.list()).single.revision, 2);
  });
}
