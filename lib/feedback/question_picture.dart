import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_message.dart';
import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'picture_mark.dart';
import 'received_feedback.dart';

/// A picture that goes with a question, and the option it stands for.
class const QuestionPictureShown({
  required final String label,
  required final Future<Uint8List> png,

  /// Null for a picture that is only context.
  final String? option,

  /// What there is to know about [option].
  final String description = '',

  /// The user's marks, in their numbered order.
  final List<PictureMark> marks = const [],
}) {
  /// The screenshot and the pictures the user sent with [feedback], with their
  /// marks if they made any.
  static List<QuestionPictureShown> sentWith(
    ReceivedFeedback feedback,
    FeedbackService service,
  ) => [
    if (feedback.hasScreenshot)
      QuestionPictureShown(
        label: feedback.hasMarkedScreenshot ? 'Your marks' : 'Your screenshot',
        png:
            (feedback.hasMarkedScreenshot
                  ? service.fetchMarkedScreenshot(feedback.id)
                  : service.fetchScreenshot(feedback.id))
              ..ignore(),
        marks: feedback.marks,
      ),
    for (final picture in feedback.pictures)
      QuestionPictureShown.ofAttached(feedback.id, picture, service),
  ];

  factory ofAttached(
    String feedbackId,
    FeedbackMessagePicture picture,
    FeedbackService service,
  ) => QuestionPictureShown(
    label: picture.label,
    png: service.fetchKeptPicture(feedbackId, picture.file)..ignore(),
    marks: picture.marks,
  );
}

/// The user's note on each numbered mark, as text that can be selected.
class const MarkNotes({super.key, required final List<String> notes})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, note) in notes.indexed)
        SelectableText(
          '${index + 1}. ${note.isEmpty ? 'No note' : note}',
          style: InboxText.detail,
        ),
    ],
  );
}

/// [picture] in a frame, or why it is not there.
class const QuestionPictureImage({
  super.key,
  required final QuestionPictureShown picture,
  final AlignmentGeometry alignment = Alignment.topCenter,
}) extends StatelessWidget {
  static const _corners = BorderRadius.all(Radius.circular(8));

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: picture.png,
    builder: (context, png) {
      if (png.hasError) {
        return Text('The picture did not load.', style: InboxText.meta);
      }
      if (!png.hasData) {
        return const Center(
          child: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      }
      // Aligned so the frame hugs the picture, whatever its shape.
      return Align(
        alignment: alignment,
        // Else a short picture leaves the rest of its height limit empty.
        heightFactor: 1,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border.all(color: EColors.borderStrong),
            borderRadius: _corners,
          ),
          child: ClipRRect(
            borderRadius: _corners,
            child: Image.memory(png.data!, fit: BoxFit.contain),
          ),
        ),
      );
    },
  );
}

/// One picture at a time, as large as the window, switching between them. Pops
/// with the option chosen there, if one was.
class const QuestionPictureViewer({
  super.key,
  required final List<QuestionPictureShown> pictures,
  required final int startingAt,
}) extends StatefulWidget {
  @override
  State<QuestionPictureViewer> createState() => _QuestionPictureViewerState();
}

class _QuestionPictureViewerState() extends State<QuestionPictureViewer> {
  /// Enough to read small text on a Mac window's screenshot from the phone.
  static const _maxZoom = 8.0;

  late int _shown = widget.startingAt;

  @override
  Widget build(BuildContext context) {
    final QuestionPictureShown picture = widget.pictures[_shown];
    return Dialog.fullscreen(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(ELayout.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _picker(),
              ELayout.vSpace.sm,
              Expanded(
                child: InteractiveViewer(
                  key: ValueKey(_shown),
                  maxScale: _maxZoom,
                  child: QuestionPictureImage(
                    picture: picture,
                    alignment: Alignment.center,
                  ),
                ),
              ),
              if (picture.marks.isNotEmpty) ...[
                ELayout.vSpace.sm,
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.3,
                  ),
                  child: SingleChildScrollView(
                    child: MarkNotes(
                      notes: [for (final mark in picture.marks) mark.note],
                    ),
                  ),
                ),
              ],
              if (picture.description.isNotEmpty) ...[
                ELayout.vSpace.sm,
                Text(picture.description, style: InboxText.detail),
              ],
              if (picture.option != null) ...[
                ELayout.vSpace.sm,
                TextButton(
                  style: inboxButtonStyle(isPrimary: true),
                  onPressed: () => Navigator.of(context).pop(picture.option),
                  child: Text('Choose ${picture.option}'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _picker() => Row(
    children: [
      Expanded(
        child: widget.pictures.length == 1
            ? Text(widget.pictures.single.label, style: EText.sectionTitle)
            : Wrap(
                spacing: ELayout.spaceXs,
                runSpacing: ELayout.spaceXs,
                children: [
                  for (final (index, picture) in widget.pictures.indexed)
                    ChoiceChip(
                      labelStyle: InboxText.detail,
                      label: Text(picture.label),
                      selected: index == _shown,
                      onSelected: (_) => setState(() => _shown = index),
                    ),
                ],
              ),
      ),
      IconButton(
        tooltip: 'Close',
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.close),
      ),
    ],
  );
}
