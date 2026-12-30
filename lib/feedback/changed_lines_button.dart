import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../commit/file_diff_card.dart';
import 'feedback_changes.dart';

/// The size of a piece of feedback's diff, as a small button on its row that
/// opens the diff.
class const ChangedLinesButton({
  super.key,
  required final FeedbackChangeCounts changeCounts,
  required final VoidCallback onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Changes',
    child: Material(
      color: EColors.surfaceRaised,
      borderRadius: const BorderRadius.all(Radius.circular(6)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onSelected,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ELayout.spaceXs + 2,
            vertical: 2,
          ),
          child: ChangedLineCounts(
            added: changeCounts.added,
            removed: changeCounts.removed,
          ),
        ),
      ),
    ),
  );
}
