import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/projects/workbench_column_headers.dart';
import 'package:ethan_workbench/projects/workbench_row_layout.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);

  const columns = WorkbenchRowColumns(
    platforms: [DeployPlatform.ios, DeployPlatform.macos],
    canRunLocally: true,
    showSource: true,
  );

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
              body: WorkbenchColumnHeaders(
                columns: columns,
                deployAction: WorkbenchColumnHeaderAction(
                  icon: Icons.rocket_launch_rounded,
                  title: 'Deploy',
                  detail: '12 changed',
                  accent: EColors.accentGlow,
                  onActivated: () {},
                ),
                deployChangesCheckedCaption: const Text('rechecks every 30s'),
                sourceAction: WorkbenchColumnHeaderAction(
                  icon: Icons.bar_chart_rounded,
                  title: 'Line age',
                  detail: '187.5k',
                  accent: EColors.accentGlow,
                  onActivated: () {},
                ),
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
