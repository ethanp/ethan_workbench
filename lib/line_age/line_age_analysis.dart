import 'line_age_cache.dart';
import 'line_age_directory_groups.dart';
import 'line_age_legend.dart';
import 'line_age_repo_groups.dart';
import 'line_age_report.dart';
import 'user_code.dart';

/// One Line age chart subject — a single repo or the Flutter fleet.
abstract class LineAgeAnalysis() {
  String get title;

  /// The fleet: groups are repos, whose shares are charted too.
  bool get comparesRepos;

  /// The domain of each file in [report], for a repo that names its domains
  /// in `line_age.yaml`; null otherwise.
  Map<String, String>? domainByFile(LineAgeReport report);

  LineAgeLegend legendFor(LineAgeReport report) {
    if (comparesRepos) {
      return LineAgeLegend.groupedBy(LineAgeRepoGroups.keyForFile, report);
    }
    final Map<String, String>? domains = domainByFile(report);
    if (domains == null) {
      return LineAgeLegend.groupedBy(LineAgeDirectoryGroups.keyForFile, report);
    }
    return LineAgeLegend.groupedBy((file) => domains[file], report);
  }

  /// Inserted between last-touched and file count (`11 repos`), or omitted.
  String? extraCaption(LineAgeReport report);

  Future<LineAgeReport> analyzeOrCached({
    void Function(LineAgeProgress progress)? onProgress,
    void Function(LineAgeReport partial)? onPartialReport,
  });

  void cancel();
}

/// Last-touched months for one git checkout, grouped by the domains in its
/// `line_age.yaml`, or by directory without one.
class RepoLineAge({
  required final String repoPath,
  required final String repoName,
}) extends LineAgeAnalysis {
  UserCode? _userCode;

  @override
  String get title => repoName;

  @override
  bool get comparesRepos => false;

  @override
  Map<String, String>? domainByFile(LineAgeReport report) {
    final UserCode? userCode = _userCode;
    if (userCode == null || !userCode.namesDomains) return null;
    return {
      for (final file in report.totalLinesByFile.keys)
        // Null for a file a stored report holds that the config has since
        // stopped counting.
        file: ?userCode.domainOf(file),
    };
  }

  @override
  String? extraCaption(LineAgeReport report) => null;

  @override
  Future<LineAgeReport> analyzeOrCached({
    void Function(LineAgeProgress progress)? onProgress,
    void Function(LineAgeReport partial)? onPartialReport,
  }) async {
    await LineAgeCache.instance.ensureLoaded();
    final gitRoot = LineAgeCache.gitRootFor(repoPath);
    if (gitRoot != null) {
      _userCode = UserCode.of(gitRoot);
      final stored = LineAgeCache.instance.lastStoredReport(gitRoot);
      if (stored != null) onPartialReport?.call(stored);
    }
    return LineAgeCache.instance.analyzeOrCached(
      repoPath,
      onProgress: onProgress,
    );
  }

  @override
  void cancel() => LineAgeCache.instance.cancelAnalyze(repoPath);
}
