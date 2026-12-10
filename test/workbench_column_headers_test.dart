import 'package:ethan_ui/ethan_ui.dart';
import 'package:workbench/projects/workbench_list_toolbar.dart';

import 'support/workbench_test_list.dart';

import 'package:workbench/projects/workbench_column_headers.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  testWidgets(
    'header actions never overflow or truncate as the window narrows',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (var windowWidth = 1300.0; windowWidth >= 320; windowWidth -= 10) {
        await tester.binding.setSurfaceSize(Size(windowWidth, 400));
        await tester.pumpWidget(
          MaterialApp(
            theme: ETheme.material3Dark,
            home: Scaffold(
              body: WorkbenchTestList(
                entries: const [],
                children: [
                  WorkbenchListToolbar(
                    changesCheck: WorkbenchChangesCheckStatus(
                      changesProgress: ValueNotifier(null),
                      checkingShown: false,
                      busy: false,
                      lastCheckedAt: DateTime.now(),
                      recheckInterval: const Duration(seconds: 30),
                      onCheckNow: () {},
                    ),
                    actions: [
                      WorkbenchListAction(
                        icon: Icons.rocket_launch_rounded,
                        title: 'Deploy',
                        detail: '12 changed',
                        accent: EColors.accentGlow,
                        onActivated: () {},
                      ),
                      WorkbenchListAction(
                        icon: Icons.bar_chart_rounded,
                        title: 'Line age',
                        detail: '187.5k',
                        accent: EColors.accentGlow,
                        onActivated: () {},
                      ),
                    ],
                  ),
                  const WorkbenchColumnHeaders(),
                ],
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: 'at $windowWidth px');
        final List<String> truncated = [
          for (final RenderParagraph paragraph in tester.renderObjectList(
            find.byType(RichText),
          ))
            if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
        ];
        expect(truncated, isEmpty, reason: 'at $windowWidth px');
      }
    },
  );
}
