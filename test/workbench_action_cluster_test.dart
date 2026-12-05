import 'package:ethan_ui/ethan_ui.dart';
import 'package:workbench/ui/widgets/workbench_action_cluster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpDeployLine(WidgetTester tester, {required double width}) {
    return tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            child: WorkbenchActionCluster(
              arrangement: WorkbenchActionClusterArrangement.stacked,
              cells: [
                WorkbenchActionClusterCell(
                  icon: Icons.phone_iphone_rounded,
                  title: 'iPhone',
                  actionName: 'Deploy to iPhone',
                  accent: EColors.accent,
                  detail: '4h ago',
                  statusLabel: 'Changed',
                  statusTone: EStatusTone.warning,
                  onActivated: () {},
                ),
                WorkbenchActionClusterCell(
                  icon: Icons.desktop_mac_rounded,
                  title: 'Mac',
                  accent: EColors.accent,
                  detail: 'Never',
                  onActivated: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The iPhone line's title-and-age text; its chip is a separate Text.
  String deployLineText(WidgetTester tester) => tester
      .widgetList<RichText>(find.byType(RichText))
      .map((richText) => richText.text.toPlainText())
      .firstWhere((text) => text.contains('ago'));

  testWidgets('a wide deploy line shows target, age, and status', (
    tester,
  ) async {
    await pumpDeployLine(tester, width: 360);
    expect(deployLineText(tester), contains('iPhone  4h ago'));
    expect(find.text('Changed'), findsOneWidget);
  });

  testWidgets('a narrow deploy line drops the target before the age', (
    tester,
  ) async {
    await pumpDeployLine(tester, width: 220);
    final String lineText = deployLineText(tester);
    expect(lineText, isNot(contains('iPhone')));
    expect(lineText, contains('4h ago'));
    expect(find.text('Changed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
