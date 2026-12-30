import 'package:path/path.dart' as p;

import '../commit/file_diff.dart';

/// A folder of changed files, for reading them as a tree.
class const ChangedFolder({
  /// Relative to the folder above. Several levels (`lib/theme`) when nothing
  /// but the next folder changed in each.
  required final String name,
  required final List<ChangedFolder> folders,
  required final List<FileDiff> files,
}) {
  /// The repo's own folder, unnamed, holding [files] by their paths.
  factory holding(List<FileDiff> files) =>
      ChangedFolder._under('', {for (final file in files) file.path: file});

  factory _under(String name, Map<String, FileDiff> filesBelow) {
    final filesHere = <FileDiff>[];
    final filesByFolder = <String, Map<String, FileDiff>>{};
    for (final MapEntry(key: relativePath, value: file) in filesBelow.entries) {
      final int slash = relativePath.indexOf('/');
      if (slash < 0) {
        filesHere.add(file);
        continue;
      }
      (filesByFolder[relativePath.substring(0, slash)] ??= {})[relativePath
              .substring(slash + 1)] =
          file;
    }
    final List<ChangedFolder> folders = [
      for (final folderName in filesByFolder.keys.toList()..sort())
        ChangedFolder._under(folderName, filesByFolder[folderName]!),
    ];
    if (name.isNotEmpty && filesHere.isEmpty && folders.length == 1) {
      return ChangedFolder(
        name: p.url.join(name, folders.single.name),
        folders: folders.single.folders,
        files: folders.single.files,
      );
    }
    return ChangedFolder(
      name: name,
      folders: folders,
      files: filesHere..sort((left, right) => left.path.compareTo(right.path)),
    );
  }

  /// Top to bottom as the tree lists them: each folder's folders first.
  Iterable<FileDiff> get filesInTreeOrder sync* {
    for (final folder in folders) {
      yield* folder.filesInTreeOrder;
    }
    yield* files;
  }
}
