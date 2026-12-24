import 'package:ethan_utils/ethan_utils.dart';

import '../commit/uncommitted_changes_cache.dart';
import '../line_age/line_age_analysis_cancelled.dart';
import '../line_age/line_age_analyzer.dart';
import '../line_age/line_age_cache.dart';

const _logger = ELogger('HomescreenSourceCache');

/// Line age and uncommitted-change caches for the projects homescreen.
class HomescreenSourceCache({required final void Function() onChanged}) {
  Future<void> loadPersistedLineAge() async {
    await LineAgeCache.instance.ensureLoaded();
    onChanged();
  }

  Future<void> refreshUncommitted(Iterable<String> projectPaths) async {
    await UncommittedChangesCache.instance.refreshAll(projectPaths);
  }

  /// Blames each git repo holding one of [projectPaths] once, so every
  /// listed project (Flutter apps and workspace repos alike) gets a line age.
  Future<void> blameDistinctGitRoots(Iterable<String> projectPaths) async {
    final Set<String> gitRoots = projectPaths
        .map(LineAgeAnalyzer.findGitRoot)
        .nonNulls
        .toSet();
    await Future.wait(gitRoots.map(_analyzeOrCachedOneGitRoot));
    onChanged();
  }

  Future<void> _analyzeOrCachedOneGitRoot(String repoPath) async {
    try {
      await LineAgeCache.instance.analyzeOrCached(repoPath);
    } on LineAgeAnalysisCancelled {
      return;
    } catch (error, stackTrace) {
      // Keep other projects blaming; this one's Line age says it failed.
      _logger.warn('Line age failed for $repoPath', error, stackTrace);
    }
  }

  void listenToUncommittedChanges() {
    UncommittedChangesCache.instance.addListener(_notify);
  }

  void stopListeningToUncommittedChanges() {
    UncommittedChangesCache.instance.removeListener(_notify);
  }

  void _notify() => onChanged();
}
