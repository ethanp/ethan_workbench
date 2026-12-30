import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/code/dart_contract_types.dart';
import 'package:workbench/commit/commit_composer.dart';
import 'package:workbench/commit/commit_diff_pane.dart';
import 'package:workbench/commit/diff_file_expansion.dart';
import 'package:workbench/commit/git_commit_notice.dart';

import 'support/working_tree_samples.dart';

void main() {
  testWidgets(
    'commit log keeps the newest notice and the button on screen in a short body',
    (tester) async {
      final messageController = TextEditingController(
        text: 'features: popover and chart legend',
      );
      addTearDown(messageController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 520,
              width: 640,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: CommitDiffPane(
                      diff: const SampleDiff(),
                      files: const [],
                      expansion: DiffFileExpansion(),
                      contractTypes: const DartContractTypes(),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: CommitComposer(
                      unfinishedAgents: const [],
                      messageController: messageController,
                      notices: [
                        for (var index = 0; index < 12; index++)
                          GitCommitNotice.info('Commit notice $index'),
                      ],
                      actionLabel: 'Push',
                      actionEnabled: true,
                      messageEnabled: false,
                      running: false,
                      onSubmit: () {},
                      onMessageChanged: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Working tree is clean'), findsOneWidget);
      expect(find.text('Push').hitTestable(), findsOneWidget);
      expect(find.text('Commit notice 11').hitTestable(), findsOneWidget);
    },
  );
}
