import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

/// Claude Code drops the server's connection, and with it every tool, when one
/// reply passes 16 MB. This is how much of a reply may be pictures, in base64.
const _inlinePictureLimit = 12 * 1024 * 1024;

/// The reply of `get_feedback`, whose text goes among pictures of the service's.
class ReplyWithPictures(final String feedbackId) {
  final _content = <Map<String, Object?>>[];

  /// The service's path of each picture block, under the feedback's.
  final _routes = Map<Map<String, Object?>, String>.identity();

  void addText(String text) => _content.add({'type': 'text', 'text': text});

  void addPicture({
    required String route,
    required List<int> bytes,
    required String mimeType,
  }) {
    final block = <String, Object?>{
      'type': 'image',
      'data': base64Encode(bytes),
      'mimeType': mimeType,
    };
    _content.add(block);
    _routes[block] = route;
  }

  /// Keeps the screenshot and then the newest pictures in the reply, as many as
  /// fit, and saves each of the others to a file the reply names in its place.
  Future<List<Map<String, Object?>>> withinTheLimit() async {
    bool isScreenshot(Map<String, Object?> block) =>
        _routes[block]!.endsWith('screenshot');
    final pictures = _content.where(_routes.containsKey).toList();
    int room = _inlinePictureLimit;
    final kept = Set<Map<String, Object?>>.identity();
    for (final picture in [
      ...pictures.where(isScreenshot),
      ...pictures.reversed.where((picture) => !isScreenshot(picture)),
    ]) {
      final int size = (picture['data']! as String).length;
      if (size > room) continue;
      room -= size;
      kept.add(picture);
    }
    return Future.wait([
      for (final block in _content)
        () async {
          final String? route = _routes[block];
          if (route == null || kept.contains(block)) return block;
          final folder = Directory(
            path.join(
              Directory.systemTemp.path,
              'feedback_pictures',
              path.basename(feedbackId),
            ),
          );
          await folder.create(recursive: true);
          final file = File(
            path.join(
              folder.path,
              '${path.basename(route)}.${(block['mimeType']! as String).split('/')[1]}',
            ),
          );
          await file.writeAsBytes(base64Decode(block['data']! as String));
          return <String, Object?>{
            'type': 'text',
            'text':
                '(Picture too large to send with the rest. Read it: ${file.path})',
          };
        }(),
    ]);
  }
}
