import 'package:material_ui/material_ui.dart';

import 'uncommitted_file_diff.dart';

/// Which file cards of a diff are open. Owned by the screen so its header's
/// expand/collapse-all and each card's own toggle share one answer.
class DiffFileExpansion({
  /// Past this many files, cards start collapsed.
  final int _fileCountThatStartsExpanded = 6,
}) extends ChangeNotifier {
  /// Every card starts collapsed, however few there are.
  factory startingCollapsed() =>
      DiffFileExpansion(fileCountThatStartsExpanded: 0);

  final _expandedByPath = <String, bool>{};
  bool? _allExpandedByHeader;

  bool isExpanded(UncommittedFileDiff file, {required int fileCount}) =>
      _expandedByPath[file.path] ??
      _allExpandedByHeader ??
      fileCount <= _fileCountThatStartsExpanded;

  void toggle(UncommittedFileDiff file, {required int fileCount}) {
    _expandedByPath[file.path] = !isExpanded(file, fileCount: fileCount);
    notifyListeners();
  }

  /// Opens the card of the file at [filePath].
  void expand(String filePath) {
    _expandedByPath[filePath] = true;
    notifyListeners();
  }

  void setAllExpanded(bool expanded) {
    _expandedByPath.clear();
    _allExpandedByHeader = expanded;
    notifyListeners();
  }

  bool areAllExpanded(List<UncommittedFileDiff> files) =>
      files.every((file) => isExpanded(file, fileCount: files.length));
}
