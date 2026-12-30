import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/factory_screen.dart';

import 'support/projects_screen_sample.dart';

/// The Factory tab on the phone and on the Mac.
void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  FactoryOwner owner(String name, {required bool isStoppable}) => FactoryOwner(
    id: name,
    name: name,
    isStoppable: isStoppable,
    processCount: 14,
    cpuPercent: 212,
    memoryMB: 1840,
  );

  final strained = FactoryReport(
    isPaused: false,
    holdReason: null,
    warnings: const ['Disk nearly full', 'High load'],
    load: 41.2,
    freeDiskGB: 12,
    gpuPercent: 37,
    gpuApps: const ['WindowServer 21%', 'Claude Helper 9%'],
    owners: [
      owner('Feedback 1f2e3d4c', isStoppable: true),
      owner('Deploys and local runs', isStoppable: true),
      owner('Workbench daemon', isStoppable: false),
    ],
    bootedSimulators: const ['iPhone 17 Pro'],
  );

  Future<List<String?>> openFactory(
    WidgetTester tester, {
    required EScreenFixture screen,
  }) async {
    screen.apply(tester);
    final stoppedOwnerIds = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: FactoryScreen(
          trigger: sampleDeployTrigger(
            const [],
            factoryReport: strained,
            stoppedOwnerIds: stoppedOwnerIds,
          ),
        ),
      ),
    );
    await tester.pump();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return stoppedOwnerIds;
  }

  for (final (screen, screenshot) in [
    (EScreenFixture.ethansIphone, 'factory_phone'),
    (EScreenFixture.macWindow(width: 900, height: 700), 'factory_mac'),
  ]) {
    testWidgets('${screen.name} fits the whole report', (tester) async {
      await openFactory(tester, screen: screen);
      expect(tester.takeException(), isNull);
      if (!autoUpdateGoldenFiles) return;
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../screenshots/$screenshot.png'),
      );
    });
  }

  testWidgets('one owner is stopped only once confirmed, and the daemon '
      'offers no stop', (tester) async {
    final List<String?> stoppedOwnerIds = await openFactory(
      tester,
      screen: EScreenFixture.ethansIphone,
    );
    expect(find.widgetWithText(TextButton, 'Stop'), findsNWidgets(2));

    await tester.tap(find.widgetWithText(TextButton, 'Stop').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(stoppedOwnerIds, isEmpty);

    await tester.tap(find.widgetWithText(TextButton, 'Stop').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Stop').last);
    await tester.pumpAndSettle();
    expect(stoppedOwnerIds, ['Feedback 1f2e3d4c']);
  });
}
