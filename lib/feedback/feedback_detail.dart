import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import '../ui/dated_fact_row.dart';
import 'feedback_status_appearance.dart';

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
        _heading(),
        ELayout.vSpace.md,
        if (feedback.message.isNotEmpty) ...[
          SelectableText(feedback.message, style: EText.body.medium),
          ELayout.vSpace.md,
        ],
        DatedFactRow(name: 'Sent', moment: feedback.sentAt),
        if (feedback.startedAt != null)
          DatedFactRow(name: 'Started', moment: feedback.startedAt),
        if (feedback.resolvedAt != null)
          DatedFactRow(name: 'Resolved', moment: feedback.resolvedAt),
        if (feedback.resolution.trimmedOrEmpty.isNotEmpty) ...[
          ELayout.vSpace.md,
          Text('What was done', style: EText.label.small.muted),
          SelectableText(feedback.resolution!, style: EText.body.medium),
        ],
        if (feedback.hasScreenshot) ...[
          ELayout.vSpace.lg,
          Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxHeight: _screenshotMaxHeight,
              ),
              child: _FeedbackScreenshotImage(
                key: ValueKey(feedback.id),
                feedbackId: feedback.id,
                service: service,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _heading() {
    return Row(
      children: [
        ProjectAppIconTile(iconPngBytes: appIcon, size: ELayout.typeSize(36)),
        ELayout.hSpace.md,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                feedback.app,
                style: EText.headline.medium.copyWith(height: 1.15),
              ),
              Text(feedback.platform, style: EText.caption),
            ],
          ),
        ),
        ELayout.hSpace.sm,
        EStatusChip(label: feedback.status.label, tone: feedback.status.tone),
      ],
    );
  }
}

class const _FeedbackScreenshotImage({
  super.key,
  required final String feedbackId,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<_FeedbackScreenshotImage> createState() =>
      _FeedbackScreenshotImageState();
}

class _FeedbackScreenshotImageState() extends State<_FeedbackScreenshotImage> {
  late final Future<Uint8List> _screenshotPng = widget.service.fetchScreenshot(
    widget.feedbackId,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _screenshotPng,
    builder: (context, screenshot) {
      if (screenshot.hasError) {
        return Text('The screenshot did not load.', style: EText.caption);
      }
      if (!screenshot.hasData) {
        return const SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      }
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(border: Border.all(color: EColors.border)),
        child: Image.memory(screenshot.data!, fit: BoxFit.contain),
      );
    },
  );
}
