import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'question_picture.dart';

/// The fix's before and after pictures, side by side so they can be compared.
/// Selecting one shows them full screen.
class const FixScreenshots({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<FixScreenshots> createState() => _FixScreenshotsState();
}

class _FixScreenshotsState() extends State<FixScreenshots> {
  static const _maxHeight = 420.0;

  late final List<QuestionPictureShown> _pictures = [
    if (widget.feedback.hasBeforeScreenshot)
      QuestionPictureShown(
        label: 'Before',
        png: widget.service.fetchBeforeScreenshot(widget.feedback.id),
      ),
    if (widget.feedback.hasAfterScreenshot)
      QuestionPictureShown(
        label: 'After',
        png: widget.service.fetchAfterScreenshot(widget.feedback.id),
      ),
  ];

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: ELayout.spaceMd,
    children: [
      for (final (index, picture) in _pictures.indexed)
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(picture.label.toUpperCase(), style: InboxText.sectionLabel),
              ELayout.vSpace.xs,
              GestureDetector(
                onTap: () => _showFullScreen(index),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: _maxHeight),
                  child: QuestionPictureImage(
                    picture: picture,
                    alignment: Alignment.topLeft,
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );

  Future<void> _showFullScreen(int index) => showDialog<void>(
    context: context,
    builder: (_) =>
        QuestionPictureViewer(pictures: _pictures, startingAt: index),
  );
}
