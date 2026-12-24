import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:path/path.dart' as path;

import 'user_code.dart';

/// The lines that count toward line age and project size: a repo's
/// [UserCode], tracked or new, without what git ignores.
class ProjectSource.at(final String gitRoot) {
  final UserCode userCode = UserCode.of(gitRoot);

  late final List<String> countedRelativePaths = _listCountedPaths();

  List<String> _listCountedPaths() {
    final process = Process.runSync(
      'git',
      ['ls-files', '-z', '--cached', '--others', '--exclude-standard'],
      workingDirectory: gitRoot,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (process.exitCode != 0) {
      throw StateError('Could not list the files in $gitRoot.');
    }
    // A set, because a file in a merge conflict is listed once per side.
    final listedPaths = (process.stdout as String).split('\u0000').toSet();
    return listedPaths.whereL(
      (relativePath) => includes(relativePath) && _isOnDisk(relativePath),
    )..sort();
  }

  /// Git still lists a deleted file until the deletion is staged. Symlinks
  /// are left out: their target counts where it lives.
  bool _isOnDisk(String relativePath) =>
      FileSystemEntity.typeSync(
        path.join(gitRoot, relativePath),
        followLinks: false,
      ) ==
      FileSystemEntityType.file;

  bool includes(String relativePath) => userCode.domainOf(relativePath) != null;

  int get lineCountAsOfToday => countedRelativePaths.fold(
    0,
    (sum, relativePath) =>
        sum + _lineCount(File(path.join(gitRoot, relativePath))),
  );

  int _lineCount(File file) {
    try {
      return file.readAsLinesSync().length;
    } on FileSystemException {
      return 0;
    }
  }
}
