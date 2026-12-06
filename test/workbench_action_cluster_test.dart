import 'package:ethan_ui/ethan_ui.dart';
import 'package:workbench/ui/widgets/workbench_action_cluster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpCells(
    WidgetTester tester,
    List<WorkbenchActionClusterCell> cells, {
    double width = 240,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            child: WorkbenchActionCluster(cells: cells),
          ),
        ),
      ),
    );
  }

  String lineText(WidgetTester tester, String containing) => tester
      .widgetList<RichText>(find.byType(RichText))
      .map((richText) => richText.text.toPlainText())
      .firstWhere((text) => text.contains(containing));

  testWidgets('a line draws exactly the text it is given', (tester) async {
    await pumpCells(tester, [
      WorkbenchActionClusterCell(
        icon: Icons.phone_iphone_rounded,
        tooltip: 'Deploy to iPhone · 4h ago · Changed',
        accent: EColors.accent,
        detail: '4h ago',
        statusLabel: 'Changed',
        statusTone: EStatusTone.warning,
        onActivated: () {},
      ),
      WorkbenchActionClusterCell(
        icon: Icons.desktop_mac_rounded,
        tooltip: 'Deploy to Mac · Never',
        accent: EColors.accent,
        statusTone: EStatusTone.warning,
        onActivated: () {},
      ),
    ]);
    expect(lineText(tester, 'ago'), '4h ago');
    expect(find.text('Changed'), findsOneWidget);
    expect(find.textContaining('Never'), findsNothing);
    expect(find.byTooltip('Deploy to Mac · Never'), findsOneWidget);
  });

  testWidgets(
    'a live line with no text keeps its target icon beside the stop',
    (tester) async {
      await pumpCells(width: WorkbenchActionCluster.iconOnlyWidth, tester, [
        WorkbenchActionClusterCell(
          icon: Icons.phone_iphone_rounded,
          tooltip: 'Running on iPhone',
          accent: EColors.accent,
          live: true,
          liveControl: const Icon(Icons.stop_circle_rounded, size: 18),
          onActivated: () {},
        ),
      ]);
      expect(find.byIcon(Icons.stop_circle_rounded), findsOneWidget);
      expect(find.byIcon(Icons.phone_iphone_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a lone cell puts its title over its detail', (tester) async {
    await pumpCells(tester, [
      WorkbenchActionClusterCell(
        icon: Icons.difference_rounded,
        title: 'Diff',
        tooltip: 'Diff · +12 / -3',
        accent: EColors.accent,
        detail: '+12 / -3',
        onActivated: () {},
      ),
    ]);
    expect(
      tester.getTopLeft(find.text('+12 / -3')).dy,
      greaterThan(tester.getBottomLeft(find.text('Diff')).dy - 1),
    );
  });
}
