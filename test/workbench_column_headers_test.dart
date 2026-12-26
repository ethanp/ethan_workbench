import 'package:ethan_ui/ethan_ui.dart';
import 'package:workbench/projects/workbench_header_actions.dart';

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
              appBar: EAppHeader(
                title: 'Deploy',
                eyebrow: 'Workbench',
                actions: [
                  WorkbenchHeaderActions(
                    actions: [
                      WorkbenchListAction(
                        icon: Icons.rocket_launch_rounded,
                        title: 'Deploy',
                        detail: '12 changed',
                        buttonLabel: '12 changed',
                        accent: EColors.accentGlow,
                        onActivated: () {},
                      ),
                      WorkbenchListAction(
                        icon: Icons.auto_awesome_rounded,
                        title: 'Commit all',
                        detail: '4 repos',
                        buttonLabel: '4 repos',
                        accent: EColors.accentGlow,
                        onActivated: () {},
                      ),
                      WorkbenchListAction(
                        icon: Icons.bar_chart_rounded,
                        title: 'Line age',
                        detail: '187.5k',
                        buttonLabel: '187.5k',
                        accent: EColors.accentGlow,
                        onActivated: () {},
                      ),
                    ],
                  ),
                ],
              ),
              body: WorkbenchTestList(
                entries: const [],
                children: [const WorkbenchColumnHeaders()],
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
        if (windowWidth == 1300) {
          expect(find.text('Commit all'), findsOneWidget);
          expect(find.text('Line age'), findsOneWidget);
        }
      }
      await tester.tap(find.byTooltip('Project actions'));
      await tester.pumpAndSettle();
      expect(find.text('Deploy · 12 changed'), findsOneWidget);
      expect(find.text('Commit all · 4 repos'), findsOneWidget);
      expect(find.text('Line age · 187.5k'), findsOneWidget);
    },
  );
}
