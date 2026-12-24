import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';

/// A picture that goes with a question, and the option it stands for.
class const QuestionPictureShown({
  required final String label,
  required final Future<Uint8List> png,

  /// Null for a picture that is only context.
  final String? option,
});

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
        return Text('The picture did not load.', style: EText.caption);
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
                  child: QuestionPictureImage(
                    picture: picture,
                    alignment: Alignment.center,
                  ),
                ),
              ),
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
        child: Wrap(
          spacing: ELayout.spaceXs,
          runSpacing: ELayout.spaceXs,
          children: [
            for (final (index, picture) in widget.pictures.indexed)
              ChoiceChip(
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
