import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

import '../line_age/line_age_analyzer.dart';
import 'git_working_tree.dart';
import 'uncommitted_change_counts.dart';

const _log = ELogger('UncommittedChangesCache');

/// Uncommitted +/− counts keyed by folder, refreshed on catalog load. A git
/// root's entry covers its whole repo; a folder inside a repo (one app of a
/// monorepo) covers only that folder.
class UncommittedChangesCache._() extends ChangeNotifier {
  static final UncommittedChangesCache instance = UncommittedChangesCache._();

  final Map<String, UncommittedChangeCounts> _countsByFolder = {};

  Future<UncommittedChangeCounts> Function(
    String gitRoot, {
    String? withinFolder,
  })?
  _countChangesOverride;

  /// Test hook. With [countChangesOverride], recounts never start git.
  void resetForTest({
    Future<UncommittedChangeCounts> Function(
      String gitRoot, {
      String? withinFolder,
    })?
    countChangesOverride,
  }) {
    _countsByFolder.clear();
    _countChangesOverride = countChangesOverride;
  }

  /// Counts for the whole repo that holds [folderPath].
  UncommittedChangeCounts? countsForRepoOf(String folderPath) {
    final gitRoot = LineAgeAnalyzer.findGitRoot(folderPath);
    if (gitRoot == null) return null;
    return _countsByFolder[path.normalize(gitRoot)];
  }

  /// Recounts the repo at [gitRoot] and answers with it.
  Future<UncommittedChangeCounts?> countedNow(String gitRoot) async {
    await refreshAll([gitRoot]);
    return countsForRepoOf(gitRoot);
  }

  /// Counts for files under [folderPath] only; null until [refreshAll] has
  /// covered it.
  UncommittedChangeCounts? countsForFolder(String folderPath) =>
      _countsByFolder[path.normalize(folderPath)];

  /// Git roots with uncommitted changes among the repos holding
  /// [folderPaths], each once, by name.
  List<String> changedReposAmong(Iterable<String> folderPaths) {
    final Set<String> gitRoots = folderPaths
        .map(LineAgeAnalyzer.findGitRoot)
        .nonNulls
        .map(path.normalize)
        .toSet();
    return gitRoots.whereL(
      (gitRoot) => !(_countsByFolder[gitRoot]?.isClean ?? true),
    )..sort(
      (left, right) => path
          .basename(left)
          .toLowerCase()
          .compareTo(path.basename(right).toLowerCase()),
    );
  }

  /// Recounts the repo holding [folderPath] and every folder of that repo
  /// already in the cache, since a commit there changes them all.
  Future<void> refreshRepoOf(String folderPath) async {
    final gitRoot = LineAgeAnalyzer.findGitRoot(folderPath);
    if (gitRoot == null) return;
    final String normalizedRoot = path.normalize(gitRoot);
    await Future.wait([
      _refreshFolder(normalizedRoot, gitRoot: normalizedRoot),
      for (final cachedFolder in _countsByFolder.keys.toList())
        if (cachedFolder != normalizedRoot &&
            path.isWithin(normalizedRoot, cachedFolder))
          _refreshFolder(cachedFolder, gitRoot: normalizedRoot),
    ]);
    notifyListeners();
  }

  /// Recounts every repo holding one of [folderPaths], plus each folder that
  /// sits inside its repo rather than at the root.
  Future<void> refreshAll(Iterable<String> folderPaths) async {
    final gitRootByFolder = <String, String>{};
    for (final folderPath in folderPaths) {
      final gitRoot = LineAgeAnalyzer.findGitRoot(folderPath);
      if (gitRoot == null) continue;
      final String normalizedRoot = path.normalize(gitRoot);
      gitRootByFolder[normalizedRoot] = normalizedRoot;
      gitRootByFolder[path.normalize(folderPath)] = normalizedRoot;
    }
    await Future.wait([
      for (final MapEntry(key: folder, value: gitRoot)
          in gitRootByFolder.entries)
        _refreshFolder(folder, gitRoot: gitRoot),
    ]);
    notifyListeners();
  }

  Future<void> _refreshFolder(String folder, {required String gitRoot}) async {
    final String? withinFolder = folder == gitRoot
        ? null
        : path.relative(folder, from: gitRoot);
    try {
      final countChangesOverride = _countChangesOverride;
      _countsByFolder[folder] = countChangesOverride != null
          ? await countChangesOverride(gitRoot, withinFolder: withinFolder)
          : await GitWorkingTree.at(gitRoot)
                .changeCounts(withinFolder: withinFolder);
    } catch (error, stackTrace) {
      _log.warn('Uncommitted counts failed for $folder', error, stackTrace);
    }
  }
}
