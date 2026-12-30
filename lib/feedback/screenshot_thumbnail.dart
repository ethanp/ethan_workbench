import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'question_picture.dart';

/// The top of one of [pictures] as a small tile with a magnifier on it.
/// Selecting it shows the whole picture and its notes, as large as the window,
/// from where the others can be switched to.
class const ScreenshotThumbnail({
  super.key,
  required final List<QuestionPictureShown> pictures,
  final int index = 0,

  /// A row of them in the diary: smaller, and without the magnifier.
  final bool isSmall = false,
}) extends StatelessWidget {
  static const _corners = BorderRadius.all(Radius.circular(8));

  Size get _size => isSmall
      ? Size(ELayout.typeSize(36), ELayout.typeSize(46))
      : Size(ELayout.typeSize(58), ELayout.typeSize(66));

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Enlarge the screenshot',
    child: Semantics(
      button: true,
      label: 'Enlarge the screenshot',
      child: Material(
        color: EColors.surfaceRaised,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: _corners,
          side: BorderSide(color: EColors.accentGlow),
        ),
        child: SizedBox.fromSize(
          size: _size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _picture(),
              if (!isSmall)
                Positioned(
                  right: ELayout.spaceXs,
                  bottom: ELayout.spaceXs,
                  child: _magnifier(),
                ),
              // Above the picture, so hover and press show on it.
              Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: () => _enlarge(context)),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _picture() => FutureBuilder(
    future: pictures[index].png,
    builder: (context, AsyncSnapshot<Uint8List> png) {
      if (png.hasError) {
        return const Icon(
          Icons.broken_image_outlined,
          color: EColors.textMuted,
        );
      }
      if (!png.hasData) return const SizedBox();
      return Image.memory(
        png.data!,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        filterQuality: FilterQuality.medium,
      );
    },
  );

  Widget _magnifier() => DecoratedBox(
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: EColors.accentDeep,
    ),
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Icon(
        Icons.zoom_in,
        size: ELayout.typeSize(14),
        color: EColors.textPrimary,
      ),
    ),
  );

  Future<void> _enlarge(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) =>
        QuestionPictureViewer(pictures: pictures, startingAt: index),
  );
}
