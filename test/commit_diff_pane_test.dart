import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/code/dart_contract_types.dart';
import 'package:workbench/commit/commit_diff_pane.dart';
import 'package:workbench/commit/diff_file_expansion.dart';
import 'package:workbench/commit/uncommitted_file_diff.dart';

import 'dart:typed_data';

import 'support/working_tree_samples.dart';

void main() {
  testWidgets('updated golden shows the before and after images', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommitDiffPane(
            diff: const SampleDiff(),
            expansion: DiffFileExpansion(),
            contractTypes: const DartContractTypes(),
            files: [
              UncommittedFileDiff(
                path: 'test/goldens/day_pace.png',
                added: 0,
                removed: 0,
                lines: const [],
                isBinary: true,
                imageChange: UncommittedImageChange.updated,
                image: UncommittedImagePreview(
                  before: _onePixelPng,
                  after: _onePixelPng,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('test/goldens/day_pace.png'), findsOneWidget);
    expect(find.text('updated image'), findsOneWidget);
    expect(find.byType(EBeforeAfterImageCompare), findsOneWidget);
    expect(find.byTooltip('Side By Side'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(2));
    expect(find.text('Binary file'), findsNothing);
  });

  testWidgets('expand all opens every file and collapse all closes them', (
    tester,
  ) async {
    final files = [
      for (var index = 0; index < 8; index++)
        UncommittedFileDiff(
          path: 'lib/file_$index.dart',
          added: 1,
          removed: 0,
          lines: const [],
          isBinary: true,
        ),
    ];
    final expansion = DiffFileExpansion();
    addTearDown(expansion.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [ExpandAllDiffsAction(files: files, expansion: expansion)],
          ),
          body: CommitDiffPane(
            diff: const SampleDiff(),
            files: files,
            expansion: expansion,
            contractTypes: const DartContractTypes(),
          ),
        ),
      ),
    );

    expect(find.text('Expand all'), findsOneWidget);
    expect(find.text('Binary file'), findsNothing);

    await tester.tap(find.text('Expand all'));
    await tester.pump();
    expect(find.text('Collapse all'), findsOneWidget);
    expect(find.text('Binary file'), findsAtLeastNWidgets(1));

    await tester.tap(find.text('Collapse all'));
    await tester.pump();
    expect(find.text('Expand all'), findsOneWidget);
    expect(find.text('Binary file'), findsNothing);
  });
}

final _onePixelPng = Uint8List.fromList([
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  0x00,
  0x00,
  0x00,
  0x0d,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x02,
  0x00,
  0x00,
  0x00,
  0x90,
  0x77,
  0x53,
  0xde,
  0x00,
  0x00,
  0x00,
  0x0c,
  0x49,
  0x44,
  0x41,
  0x54,
  0x08,
  0xd7,
  0x63,
  0xf8,
  0xcf,
  0xc0,
  0x00,
  0x00,
  0x00,
  0x03,
  0x00,
  0x01,
  0x00,
  0x05,
  0xfe,
  0x02,
  0xfe,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4e,
  0x44,
  0xae,
  0x42,
  0x60,
  0x82,
]);
