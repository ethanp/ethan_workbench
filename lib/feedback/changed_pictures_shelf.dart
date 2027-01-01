import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

import '../commit/file_diff.dart';
import 'picture_compare_dialog.dart';

/// A picture a feedback's diff changed. Its two versions are read when first
/// looked at, and kept.
class ChangedPicture({
  required final FileDiff file,

  /// Named under the picture, when the diff spans several repos.
  required final String? repoName,
  required final Future<DiffImagePreview> Function(DiffBlobs blobs) readImage,
}) {
  Future<DiffImagePreview>? _image;

  Future<DiffImagePreview> get image => _image ??= _read();

  Future<DiffImagePreview> _read() => readImage(file.blobs!)
    // A failed read is forgotten, to be tried again.
    ..then((_) {}, onError: (Object _) => _image = null).ignore();

  String get fileName => path.basename(file.path);

  /// What the file's name does not say: that it is new or gone, and its repo.
  String get note => [
    if (file.imageChange != DiffImageChange.updated) file.imageChange!.caption,
    ?repoName,
  ].join(' · ');

  Future<void> showCompareDialog(BuildContext context) =>
      showPictureCompareDialog(
        context,
        title: fileName,
        pictures: image.then((image) => [?image.before, ?image.after]),
        mode: EBeforeAfterCompareMode.divider,
      );
}

/// The changed pictures ahead of the code, each half old and half new. Selecting
/// one compares it in full. A sliver, so that only pictures scrolled to are
/// read.
class const ChangedPicturesShelf({
  super.key,
  required final List<ChangedPicture> pictures,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // One picture with a note gives every tile the line, so that their
    // pictures stay the same size.
    final bool reservesNoteLine = pictures.any(
      (picture) => picture.note.isNotEmpty,
    );
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: ELayout.spaceSm),
            child: Text(
              pictures.length == 1
                  ? '1 picture changed'
                  : '${pictures.length} pictures changed',
              style: EText.sectionTitle,
            ),
          ),
        ),
        SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: ELayout.typeSize(220),
            mainAxisExtent: ELayout.typeSize(290),
            mainAxisSpacing: ELayout.spaceMd,
            crossAxisSpacing: ELayout.spaceSm,
          ),
          itemCount: pictures.length,
          itemBuilder: (context, index) => _PictureTile(
            key: ObjectKey(pictures[index]),
            picture: pictures[index],
            reservesNoteLine: reservesNoteLine,
          ),
        ),
      ],
    );
  }
}

class const _PictureTile({
  super.key,
  required final ChangedPicture picture,
  required final bool reservesNoteLine,
}) extends StatefulWidget {
  @override
  State<_PictureTile> createState() => _PictureTileState();
}

class _PictureTileState() extends State<_PictureTile> {
  /// Enough for a tile on a dense screen, and far less than a screenshot's own.
  static const _decodedWidth = 600;

  late Future<DiffImagePreview> _image = widget.picture.image;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.picture.file.path,
    child: InkWell(
      borderRadius: ELayout.borderRadiusSm,
      onTap: () => unawaited(widget.picture.showCompareDialog(context)),
      child: Column(
        spacing: ELayout.spaceXs,
        children: [
          Expanded(child: Center(child: _thumbnail())),
          _caption(widget.picture.fileName),
          if (widget.reservesNoteLine) _caption(widget.picture.note),
        ],
      ),
    ),
  );

  Widget _caption(String text) => Text(
    text,
    style: EText.caption,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );

  Widget _thumbnail() => FutureBuilder(
    future: _image,
    builder: (context, read) {
      if (read.hasError) return _readAgain('${read.error}');
      final DiffImagePreview? image = read.data;
      if (image == null) {
        return const Icon(Icons.hourglass_empty, color: EColors.textMuted);
      }
      return ClipRRect(
        borderRadius: ELayout.borderRadiusSm,
        child: switch ((image.before, image.after)) {
          (final before?, final after?) => _halfOldHalfNew(before, after),
          (final before, final after) => _version((after ?? before)!),
        },
      );
    },
  );

  /// The new picture fills the left of the divider, as in the full compare.
  Widget _halfOldHalfNew(Uint8List before, Uint8List after) => Stack(
    children: [
      _version(before),
      Positioned.fill(
        child: ClipRect(clipper: const _LeftHalf(), child: _version(after)),
      ),
      const Positioned.fill(
        child: Center(
          child: SizedBox(
            width: 2,
            height: double.infinity,
            child: ColoredBox(color: EColors.accentGlow),
          ),
        ),
      ),
    ],
  );

  Widget _version(Uint8List bytes) => Image.memory(
    bytes,
    cacheWidth: _decodedWidth,
    fit: BoxFit.contain,
    alignment: Alignment.topCenter,
    filterQuality: FilterQuality.medium,
    errorBuilder: (context, error, stackTrace) =>
        Text('Could not decode image', style: EText.caption),
  );

  Widget _readAgain(String errorMessage) => Tooltip(
    message: errorMessage,
    child: TextButton(
      onPressed: () => setState(() {
        _image = widget.picture.image;
      }),
      child: const Text('Could not load. Retry', textAlign: TextAlign.center),
    ),
  );
}

class const _LeftHalf() extends CustomClipper<Rect> {
  @override
  Rect getClip(Size size) => Offset.zero & Size(size.width / 2, size.height);

  @override
  bool shouldReclip(_LeftHalf oldClipper) => false;
}
