import 'dart:io';

import 'package:path/path.dart' as path;

/// The pictures too large for a reply of `get_feedback`, which sessions read
/// from files instead: a folder for each item, in the temp directory. Reading
/// an item again saves its pictures again.
class const SavedPictures(final Directory _folder) {
  new onThisMac()
    : this(
        Directory(path.join(Directory.systemTemp.path, 'feedback_pictures')),
      );

  Directory of(String feedbackId) =>
      Directory(path.join(_folder.path, path.basename(feedbackId)));

  /// Removes the folders of all items but [openFeedbackIds], and returns how
  /// many.
  Future<int> removeAllBut(Set<String> openFeedbackIds) async {
    if (!await _folder.exists()) return 0;
    var removedCount = 0;
    for (final itemFolder in _folder.listSync().whereType<Directory>()) {
      if (openFeedbackIds.contains(path.basename(itemFolder.path))) continue;
      await itemFolder.delete(recursive: true);
      removedCount++;
    }
    return removedCount;
  }
}
