import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/deploy/deploy_checklist.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/plans/implementation_plan.dart';
import 'package:workbench/plans/implementation_plans_view.dart';

import 'support/projects_screen_sample.dart';

void main() {
  for (final width in [390.0, 950.0]) {
    testWidgets('shows readiness and separate install evidence at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var accepted = false;
      var offline = false;
      final now = DateTime(2026, 12, 30);
      final macJob = DeployJob(
        jobId: 'job-1',
        projectId: 'notes',
        projectName: 'Notes',
        platform: DeployPlatform.macos,
        force: false,
        status: DeployJobStatus.succeeded,
        log: '',
        createdAt: now,
        checklist: [
          DeployChecklistItem(
            id: 'installing',
            label: 'Install to Applications',
            status: DeployChecklistItemStatus.done,
            finishedAt: now,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImplementationPlansView(
              fetchPlans: () async {
                if (offline) throw StateError('offline');
                return [
                  ImplementationPlan(
                    id: 'plan',
                    title: 'Deploy iteration',
                    objective: 'Try changes sooner',
                    documentPath: 'docs/product/DEPLOY_ITERATION.md',
                    revision: accepted ? 2 : 1,
                    updatedAt: now,
                    assignments: [
                      ImplementationAssignment(
                        id: 'A',
                        title: 'Job records',
                        track: 'Deploy',
                        prerequisites: const [],
                        owner: 'Codex',
                        state: accepted
                            ? AssignmentState.accepted
                            : AssignmentState.inProgress,
                        reportedTests: 'Local checks',
                        deployJobIds: ['job-1', 'missing'],
                      ),
                      const ImplementationAssignment(
                        id: 'B',
                        title: 'Queue priority',
                        track: 'Deploy',
                        prerequisites: ['A'],
                      ),
                    ],
                  ),
                ];
              },
              trigger: sampleDeployTrigger(const [], activeJob: macJob),
              openSession: (_) {},
              hasSession: (_) => false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deploy iteration'));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for A'), findsOneWidget);

      accepted = true;
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);
      await tester.tap(find.text('A. Job records'));
      await tester.pumpAndSettle();
      expect(find.text('Local checks'), findsOneWidget);
      expect(find.text('Reported tests'), findsOneWidget);
      expect(find.text('Verified tests'), findsNothing);
      expect(find.text('Accepted'), findsWidgets);
      expect(find.text('Installed'), findsOneWidget);
      expect(find.text('Deploy evidence unavailable'), findsOneWidget);

      offline = true;
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text('Mac unavailable'), findsOneWidget);
      expect(find.text('Last seen: Installed'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
