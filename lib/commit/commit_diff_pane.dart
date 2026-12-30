import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../code/dart_contract_types.dart';
import 'diff_file_expansion.dart';
import 'file_diff_card.dart';
import 'repo_working_tree.dart';
import 'uncommitted_file_diff.dart';

class const CommitDiffPane({
  /// Where [files] came from, to read more of one.
  required final UncommittedDiff diff,
  required final List<UncommittedFileDiff> files,
  required final DiffFileExpansion expansion,
  required final DartContractTypes contractTypes,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) {
      return const EEmptyState(
        icon: Icons.check_circle_outline_rounded,
        title: 'Working tree is clean',
        message: 'No local uncommitted changes.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        ELayout.spaceLg,
        ELayout.spaceSm,
        ELayout.spaceLg,
        ELayout.spaceMd,
      ),
      itemCount: files.length,
      separatorBuilder: (context, index) => ELayout.vSpace.sm,
      itemBuilder: (context, index) => FileDiffCard(
        diff: diff,
        file: files[index],
        fileCount: files.length,
        expansion: expansion,
        contractTypes: contractTypes,
      ),
    );
  }
}

/// Header action that opens every file card, or closes them all once every
/// one is open.
class const ExpandAllDiffsAction({
  required final List<UncommittedFileDiff> files,
  required final DiffFileExpansion expansion,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: expansion,
      builder: (context, _) {
        final allExpanded = expansion.areAllExpanded(files);
        return TextButton(
          onPressed: () => expansion.setAllExpanded(!allExpanded),
          child: Text(allExpanded ? 'Collapse all' : 'Expand all'),
        );
      },
    );
  }
}
