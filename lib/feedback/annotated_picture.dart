import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'question_picture.dart';

/// A whole picture with the note on each of its marks beside that mark, joined
/// by a line. A picture too wide to stay readable with notes beside it has them
/// listed under it instead, by number. Selecting the picture shows it as large
/// as the window.
class const AnnotatedPicture({
  super.key,
  required final List<QuestionPictureShown> pictures,
  final int index = 0,
}) extends StatelessWidget {
  static const _tallest = 560.0;

  /// The shortest a picture may get to make room for notes beside it.
  static const _shortestBesideNotes = 240.0;
  static const _gap = ELayout.spaceMd;
  static const _corners = BorderRadius.all(Radius.circular(10));

  QuestionPictureShown get _picture => pictures[index];

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _picture.png,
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
      return LayoutBuilder(
        builder: (context, constraints) =>
            _composed(context, constraints.maxWidth, png.data!),
      );
    },
  );

  Widget _composed(BuildContext context, double width, Uint8List png) {
    // A PNG states its size in its header, so the page can be laid out before
    // the picture is decoded.
    final header = ByteData.sublistView(png, 16, 24);
    final pixelSize = Size(
      header.getUint32(0).toDouble(),
      header.getUint32(4).toDouble(),
    );
    final double tallestWidth = _tallest * pixelSize.aspectRatio;
    final double widthBesideNotes = math.min(
      width - _gap - ELayout.typeSize(132),
      tallestWidth,
    );
    final bool hasNotes = _picture.marks.any((mark) => mark.note.isNotEmpty);
    if (hasNotes &&
        widthBesideNotes / pixelSize.aspectRatio >= _shortestBesideNotes) {
      // Centred: a wide window has room left over beside the notes.
      return Center(
        child: _NotesInMargin(
          pictureWidth: widthBesideNotes,
          gap: _gap,
          lineStarts: [
            for (final mark in _picture.marks)
              if (mark.note.isNotEmpty)
                Offset(mark.lineStart.x, mark.lineStart.y) *
                    (widthBesideNotes / pixelSize.width),
          ],
          children: [
            _framedPicture(context, png, pixelSize),
            for (final mark in _picture.marks)
              if (mark.note.isNotEmpty) _marginNote(mark.note),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: SizedBox(
            width: math.min(width, tallestWidth),
            child: _framedPicture(context, png, pixelSize),
          ),
        ),
        for (final (index, mark) in _picture.marks.indexed)
          if (mark.note.isNotEmpty) _numberedNote(index + 1, mark.note),
      ],
    );
  }

  Widget _framedPicture(BuildContext context, Uint8List png, Size pixelSize) =>
      AspectRatio(
        aspectRatio: pixelSize.aspectRatio,
        child: Semantics(
          button: true,
          label: 'Enlarge the screenshot',
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: const BoxDecoration(borderRadius: _corners),
            foregroundDecoration: BoxDecoration(
              borderRadius: _corners,
              border: Border.all(color: EColors.borderStrong),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.memory(
                  png,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
                // Above the picture, so hover and press show on it.
                Tooltip(
                  message: 'Enlarge the screenshot',
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: () => _enlarge(context)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _marginNote(String note) => ClipRRect(
    borderRadius: _corners,
    child: Container(
      padding: const EdgeInsets.all(ELayout.spaceSm),
      decoration: const BoxDecoration(
        color: EColors.surfaceRaised,
        border: Border(
          left: BorderSide(color: FeedbackMarkup.markColor, width: 3),
        ),
      ),
      child: Text(
        note,
        style: InboxText.detail.copyWith(color: EColors.textPrimary),
      ),
    ),
  );

  Widget _numberedNote(int number, String note) => Padding(
    padding: const EdgeInsets.only(top: ELayout.spaceSm),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$number  ',
            style: const TextStyle(
              color: FeedbackMarkup.markColor,
              fontWeight: FontWeight.w700,
            ),
          ),
          TextSpan(text: note),
        ],
      ),
      style: InboxText.detail.copyWith(color: EColors.textPrimary),
    ),
  );

  Future<void> _enlarge(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) =>
        QuestionPictureViewer(pictures: pictures, startingAt: index),
  );
}

/// The picture at the left and, for each of [lineStarts], a note at the right,
/// level with it where the notes above leave room. The first child is the
/// picture; the notes follow in the order of [lineStarts].
class const _NotesInMargin({
  required final double pictureWidth,
  required final double gap,

  /// Where each note's line begins, from the picture's top left.
  required final List<Offset> lineStarts,
  required super.children,
}) extends MultiChildRenderObjectWidget {
  @override
  _RenderNotesInMargin createRenderObject(BuildContext context) =>
      _RenderNotesInMargin(pictureWidth, gap, lineStarts);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderNotesInMargin renderObject,
  ) {
    renderObject
      ..pictureWidth = pictureWidth
      ..gap = gap
      ..lineStarts = lineStarts
      ..markNeedsLayout();
  }
}

class _MarginSlot() extends ContainerBoxParentData<RenderBox>;

class _RenderNotesInMargin(
  var double pictureWidth,
  var double gap,
  var List<Offset> lineStarts,
) extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _MarginSlot>,
        RenderBoxContainerDefaultsMixin<RenderBox, _MarginSlot> {
  static const _widestNote = 320.0;
  static const _betweenNotes = ELayout.spaceSm;

  /// How far from a note's top or bottom its line may meet it.
  static const _lineInset = 14.0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MarginSlot) child.parentData = _MarginSlot();
  }

  @override
  void performLayout() {
    final RenderBox picture = firstChild!
      ..layout(
        BoxConstraints.tightFor(width: pictureWidth),
        parentUsesSize: true,
      );
    final double noteLeft = pictureWidth + gap;
    final double noteWidth = math.min(
      _widestNote,
      constraints.maxWidth - noteLeft,
    );
    final notes = getChildrenAsList().sublist(1);
    for (final note in notes) {
      note.layout(
        BoxConstraints.tightFor(width: noteWidth),
        parentUsesSize: true,
      );
    }
    final List<double> tops = _noteTops(notes, picture.size.height);
    double bottom = picture.size.height;
    for (final (index, note) in notes.indexed) {
      (note.parentData! as _MarginSlot).offset = Offset(noteLeft, tops[index]);
      bottom = math.max(bottom, tops[index] + note.size.height);
    }
    size = constraints.constrain(Size(noteLeft + noteWidth, bottom));
  }

  /// Each note centred on its line's start, moved as little as keeps them from
  /// overlapping and, when they all fit, within the picture's height.
  List<double> _noteTops(List<RenderBox> notes, double pictureHeight) {
    final order = [for (var index = 0; index < notes.length; index++) index]
      ..sort((a, b) => lineStarts[a].dy.compareTo(lineStarts[b].dy));
    final tops = List<double>.filled(notes.length, 0);
    double floor = 0;
    for (final index in order) {
      final double height = notes[index].size.height;
      tops[index] = math.max(floor, lineStarts[index].dy - height / 2);
      floor = tops[index] + height + _betweenNotes;
    }
    double ceiling = pictureHeight;
    for (final index in order.reversed) {
      tops[index] = math.min(tops[index], ceiling - notes[index].size.height);
      ceiling = tops[index] - _betweenNotes;
    }
    // Too many to fit: the column runs on below the picture.
    floor = 0;
    for (final index in order) {
      tops[index] = math.max(floor, tops[index]);
      floor = tops[index] + notes[index].size.height + _betweenNotes;
    }
    return tops;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
    final Paint line = Paint()
      ..color = FeedbackMarkup.markColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final (index, note) in getChildrenAsList().sublist(1).indexed) {
      final Offset start = lineStarts[index];
      final Offset noteAt = (note.parentData! as _MarginSlot).offset;
      final double meets = start.dy.clamp(
        noteAt.dy + _lineInset,
        math.max(
          noteAt.dy + _lineInset,
          noteAt.dy + note.size.height - _lineInset,
        ),
      );
      context.canvas.drawPath(
        Path()
          ..moveTo(offset.dx + start.dx, offset.dy + start.dy)
          ..lineTo(offset.dx + pictureWidth, offset.dy + start.dy)
          ..lineTo(offset.dx + noteAt.dx, offset.dy + meets),
        line,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
