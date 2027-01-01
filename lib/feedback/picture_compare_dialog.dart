import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';

/// Pictures as large as the window: compared when there are two, the old one
/// first, and zoomable when there is one.
Future<void> showPictureCompareDialog(
  BuildContext context, {
  required String title,

  /// Read as the dialog opens.
  required Future<List<Uint8List>> pictures,
  required EBeforeAfterCompareMode mode,
}) {
  pictures.ignore();
  return showDialog<void>(
    context: context,
    builder: (context) => Dialog.fullscreen(
      // Darker than a surface, against which the slider's track is lost.
      backgroundColor: EColors.background,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(ELayout.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(title, style: EText.sectionTitle)),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              ELayout.vSpace.sm,
              Expanded(
                child: FutureBuilder(
                  future: pictures,
                  builder: (context, fetch) {
                    if (fetch.hasError) {
                      return Center(
                        child: Text(
                          'The pictures could not be read.',
                          style: InboxText.detail,
                        ),
                      );
                    }
                    return switch (fetch.data) {
                      null => const Center(child: CircularProgressIndicator()),
                      [final before, final after] => EBeforeAfterImageCompare(
                        beforeBytes: before,
                        afterBytes: after,
                        mode: mode,
                      ),
                      final single => InteractiveViewer(
                        maxScale: 8,
                        child: Image.memory(single.single),
                      ),
                    };
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
