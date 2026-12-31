import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/projects/source_changes_progress.dart';
import 'package:workbench/projects/workbench_changes_check_status.dart';

/// Every frame redraws the whole window, so what Workbench does by itself must
/// not ask for one until it has something new to show.
void main() {
  testWidgets('a slow change check draws nothing between its steps', (
    tester,
  ) async {
    final changesProgress = ValueNotifier<SourceChangesProgress?>(null);
    addTearDown(changesProgress.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkbenchChangesCheckStatus(
            changesProgress: changesProgress,
            checkingShown: true,
            busy: true,
            lastCheckedAt: null,
            recheckInterval: const Duration(seconds: 30),
            onCheckNow: () {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
