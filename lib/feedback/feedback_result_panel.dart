import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../commit/file_diff_card.dart';
import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import 'feedback_changes_dialog.dart';
import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'question_picture.dart';
import 'received_feedback.dart';
import 'screenshot_thumbnail.dart';

/// What came of resolved feedback: what was done about it, and the fix
/// pictured before and after when it shows on screen.
class const FeedbackResultPanel({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,

  /// Where [showFeedbackChangesDialog] reads the repos the fix landed in.
  required final SourceRepos sourceRepos,
  required final Future<List<WorkbenchProject>> Function() listProjects,
}) extends StatefulWidget {
  @override
  State<FeedbackResultPanel> createState() => _FeedbackResultPanelState();
}

class _FeedbackResultPanelState() extends State<FeedbackResultPanel> {
  /// Below this the words go above the pictures instead of beside them.
  static double get _sideBySideMinWidth => ELayout.typeSize(400);

  /// Fetched once, though the detail rebuilds on every poll.
  late final List<QuestionPictureShown> _pictures = [
    if (widget.feedback.hasBeforeScreenshot)
      QuestionPictureShown(
        label: 'Before',
        png: widget.service.fetchBeforeScreenshot(widget.feedback.id)..ignore(),
      ),
    if (widget.feedback.hasAfterScreenshot)
      QuestionPictureShown(
        label: 'After',
        png: widget.service.fetchAfterScreenshot(widget.feedback.id)..ignore(),
      ),
  ];

  @override
  Widget build(BuildContext context) => InboxPanel(
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: LayoutBuilder(
      builder: (context, constraints) {
        if (_pictures.isEmpty) return _whatWasDone();
        if (constraints.maxWidth < _sideBySideMinWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ELayout.spaceMd,
            children: [_whatWasDone(), _beforeAndAfter()],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: ELayout.spaceLg,
          children: [
            _beforeAndAfter(),
            Expanded(child: _whatWasDone()),
          ],
        );
      },
    ),
  );

  Widget _whatWasDone() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'RESULT',
        style: InboxText.sectionLabel.copyWith(color: EColors.success),
      ),
      ELayout.vSpace.xs,
      SelectableText(
        widget.feedback.resolution.trimmedOrEmpty.isEmpty
            ? 'Nothing was written about what was done.'
            : widget.feedback.resolution!,
        style: InboxText.detail,
      ),
      if (widget.feedback.changeCounts case final changeCounts?) ...[
        ELayout.vSpace.sm,
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: inboxButtonStyle(),
            onPressed: () => showFeedbackChangesDialog(
              context,
              feedbackId: widget.feedback.id,
              changeCounts: changeCounts,
              service: widget.service,
              sourceRepos: widget.sourceRepos,
              listProjects: widget.listProjects,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: ELayout.spaceSm,
              children: [
                const Text('Changes'),
                ChangedLineCounts(
                  added: changeCounts.added,
                  removed: changeCounts.removed,
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  Widget _beforeAndAfter() => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: ELayout.spaceMd,
    children: [
      for (final (index, picture) in _pictures.indexed)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: ELayout.spaceXs,
          children: [
            Text(picture.label.toUpperCase(), style: InboxText.sectionLabel),
            ScreenshotThumbnail(pictures: _pictures, index: index),
          ],
        ),
    ],
  );
}
