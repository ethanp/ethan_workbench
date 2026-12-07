import 'package:ethan_ui/ethan_ui.dart';
import 'package:workbench/projects/workbench_row_cell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpCells(
    WidgetTester tester,
    List<WorkbenchRowCell> cells, {
    double width = 240,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            child: Column(mainAxisSize: MainAxisSize.min, children: cells),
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
      WorkbenchRowCell(
        icon: Icons.phone_iphone_rounded,
        tooltip: 'Deploy to iPhone · 4h ago · Changed',
        accent: EColors.accent,
        value: const TextSpan(text: '4h ago'),
        statusWord: 'Changed',
        statusTone: EStatusTone.warning,
        onActivated: () {},
      ),
      WorkbenchRowCell(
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
      await pumpCells(
        width: WorkbenchRowCell.widthFor(
          textScaler: TextScaler.noScaling,
          hasTrailingControl: true,
          minimumTargetSize: kMinInteractiveDimension,
        ),
        tester,
        [
          WorkbenchRowCell(
            icon: Icons.phone_iphone_rounded,
            tooltip: 'Running on iPhone',
            accent: EColors.accent,
            trailingControl: const Icon(Icons.stop_circle_rounded, size: 18),
            onActivated: () {},
          ),
        ],
      );
      expect(find.byIcon(Icons.stop_circle_rounded), findsOneWidget);
      expect(find.byIcon(Icons.phone_iphone_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a lone cell puts its title beside its value', (tester) async {
    await pumpCells(tester, [
      WorkbenchRowCell(
        icon: Icons.difference_rounded,
        title: 'Diff',
        tooltip: 'Diff · +12 / -3',
        accent: EColors.accent,
        value: const TextSpan(text: '+12 / -3'),
        onActivated: () {},
      ),
    ]);
    expect(
      tester.getTopLeft(find.text('+12 / -3')).dx,
      greaterThan(tester.getTopRight(find.text('Diff')).dx - 1),
    );
  });
}
