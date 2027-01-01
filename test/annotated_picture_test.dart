import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/feedback/annotated_picture.dart';
import 'package:workbench/feedback/picture_mark.dart';
import 'package:workbench/feedback/question_picture.dart';

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  /// Shows a picture of [size] with [marks], 380 wide as on the phone.
  Future<void> show(
    WidgetTester tester,
    Size size,
    List<PictureMark> marks,
  ) async {
    final Uint8List png = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFF204060), BlendMode.src);
      final ui.Image image = await recorder.endRecording().toImage(
        size.width.round(),
        size.height.round(),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes!.buffer.asUint8List();
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Center(
              child: SizedBox(
                width: 380,
                child: AnnotatedPicture(
                  pictures: [
                    QuestionPictureShown(
                      label: 'Your marks',
                      png: Future.value(png),
                      marks: marks,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.loadImages();
    await tester.pump();
  }

  Rect pictureRect(WidgetTester tester) => tester.getRect(find.byType(Image));

  Rect noteRect(WidgetTester tester, String note) => tester.getRect(
    find.ancestor(of: find.text(note), matching: find.byType(ClipRRect)).first,
  );

  testWidgets('each note is beside the picture, level with its mark', (
    tester,
  ) async {
    await show(tester, const Size(430, 932), const [
      PictureMark(note: 'Lower', lineStart: Point(400, 700)),
      PictureMark(note: '', lineStart: Point(400, 450)),
      PictureMark(note: 'Upper', lineStart: Point(200, 200)),
    ]);

    final Rect picture = pictureRect(tester);
    final double scale = picture.width / 430;
    for (final (note, markAt) in [('Lower', 700.0), ('Upper', 200.0)]) {
      expect(noteRect(tester, note).left, greaterThan(picture.right));
      expect(
        noteRect(tester, note).center.dy,
        moreOrLessEquals(picture.top + markAt * scale, epsilon: 1),
      );
    }
    expect(find.textContaining('No note'), findsNothing);
  });

  testWidgets('crowded notes never overlap, and stay beside the picture', (
    tester,
  ) async {
    await show(tester, const Size(430, 932), [
      for (var index = 0; index < 4; index++)
        PictureMark(note: 'Note $index', lineStart: const Point(300, 920)),
    ]);

    final notes = [
      for (var index = 0; index < 4; index++) noteRect(tester, 'Note $index'),
    ];
    for (var index = 1; index < notes.length; index++) {
      expect(notes[index].top, greaterThan(notes[index - 1].bottom));
    }
    expect(
      notes.last.bottom,
      lessThanOrEqualTo(pictureRect(tester).bottom + 0.1),
    );
  });

  testWidgets('more notes than fit run on below the picture', (tester) async {
    await show(tester, const Size(430, 932), [
      for (var index = 0; index < 20; index++)
        PictureMark(note: 'Note $index', lineStart: const Point(300, 400)),
    ]);

    expect(
      noteRect(tester, 'Note 0').top,
      greaterThanOrEqualTo(pictureRect(tester).top),
    );
    expect(
      noteRect(tester, 'Note 19').bottom,
      greaterThan(pictureRect(tester).bottom),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wide picture keeps its width, with numbered notes below', (
    tester,
  ) async {
    await show(tester, const Size(1600, 900), const [
      PictureMark(note: '', lineStart: Point(100, 100)),
      PictureMark(note: 'Too far right', lineStart: Point(1500, 100)),
    ]);

    final Rect picture = pictureRect(tester);
    expect(picture.width, 380);
    final Finder note = find.textContaining('Too far right');
    expect(tester.widget<Text>(note).textSpan!.toPlainText(), startsWith('2'));
    expect(tester.getTopLeft(note).dy, greaterThan(picture.bottom));
  });
}
