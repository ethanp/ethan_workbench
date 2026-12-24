import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/dated_fact_row.dart';
import 'feedback_progress_panel.dart';
import 'feedback_status_appearance.dart';
import 'fix_screenshots.dart';
import 'inbox_style.dart';
import 'question_picture.dart';

/// One piece of feedback in full, with its screenshot and what became of it.
class const FeedbackDetail({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
  required final Uint8List? appIcon,
}) extends StatelessWidget {
  static const _screenshotMaxHeight = 640.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InboxDetailHeading(
          appIcon: appIcon,
          title: feedback.app,
          subtitle: feedback.platform,
          trailing: EStatusChip(
            label: feedback.status.label,
            tone: feedback.status.tone,
          ),
        ),
        ELayout.vSpace.md,
        if (feedback.message.isNotEmpty) ...[
          SelectableText(feedback.message, style: InboxText.detail),
          ELayout.vSpace.md,
        ],
        if (feedback.status != FeedbackStatus.resolved) ...[
          FeedbackProgressPanel(feedback: feedback),
          ELayout.vSpace.md,
        ],
        DatedFactRow(name: 'Sent', moment: feedback.sentAt),
        if (feedback.startedAt != null)
          DatedFactRow(name: 'Started', moment: feedback.startedAt),
        if (feedback.resolvedAt != null)
          DatedFactRow(name: 'Resolved', moment: feedback.resolvedAt),
        if (feedback.resolution.trimmedOrEmpty.isNotEmpty) ...[
          ELayout.vSpace.md,
          Text('WHAT WAS DONE', style: InboxText.sectionLabel),
          SelectableText(feedback.resolution!, style: InboxText.detail),
        ],
        if (feedback.hasBeforeScreenshot || feedback.hasAfterScreenshot) ...[
          ELayout.vSpace.md,
          FixScreenshots(
            key: ValueKey((
              feedback.id,
              feedback.hasBeforeScreenshot,
              feedback.hasAfterScreenshot,
            )),
            feedback: feedback,
            service: service,
          ),
        ],
        if (feedback.markNotes.isNotEmpty) ...[
          ELayout.vSpace.md,
          Text('MARKED ON THE SCREENSHOT', style: InboxText.sectionLabel),
          for (final (index, note) in feedback.markNotes.indexed)
            SelectableText(
              '${index + 1}. ${note.isEmpty ? 'No note' : note}',
              style: InboxText.detail,
            ),
        ],
        if (feedback.hasScreenshot) ...[
          ELayout.vSpace.lg,
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _screenshotMaxHeight),
            child: _FeedbackScreenshot(
              key: ValueKey(feedback.id),
              feedback: feedback,
              service: service,
            ),
          ),
        ],
      ],
    );
  }
}

class const _FeedbackScreenshot({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<_FeedbackScreenshot> createState() => _FeedbackScreenshotState();
}

class _FeedbackScreenshotState() extends State<_FeedbackScreenshot> {
  /// With the marks on it when the user made any.
  late final QuestionPictureShown _screenshot = QuestionPictureShown(
    label: 'Screenshot',
    option: null,
    png: widget.feedback.hasMarkedScreenshot
        ? widget.service.fetchMarkedScreenshot(widget.feedback.id)
        : widget.service.fetchScreenshot(widget.feedback.id),
  );

  @override
  Widget build(BuildContext context) =>
      QuestionPictureImage(picture: _screenshot, alignment: Alignment.topLeft);
}
