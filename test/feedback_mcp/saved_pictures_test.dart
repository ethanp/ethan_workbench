import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/feedback_mcp/saved_pictures.dart';

void main() {
  test('only the pictures of open feedback stay', () async {
    final Directory folder = Directory.systemTemp.createTempSync('pictures');
    addTearDown(() => folder.deleteSync(recursive: true));
    final pictures = SavedPictures(folder);
    for (final id in ['open', 'resolved']) {
      File(path.join(pictures.of(id).path, 'one.png'))
          .createSync(recursive: true);
    }
    expect(await pictures.removeAllBut({'open'}), 1);
    expect(pictures.of('open').existsSync(), isTrue);
    expect(pictures.of('resolved').existsSync(), isFalse);
  });
}
