import 'line_age_cache.dart';
import 'line_age_directory_groups.dart';
import 'line_age_legend.dart';
import 'line_age_report.dart';
import 'user_code.dart';

/// One Line age chart subject — a single repo or the Flutter fleet.
abstract class LineAgeAnalysis() {
  String get title;

  LineAgeLegend legendFor(LineAgeReport report);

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
}) implements LineAgeAnalysis {
  UserCode? _userCode;

  @override
  String get title => repoName;

  @override
  LineAgeLegend legendFor(LineAgeReport report) {
    final UserCode? userCode = _userCode;
    if (userCode == null || !userCode.namesDomains) {
      return LineAgeLegend.groupedBy(LineAgeDirectoryGroups.keyForFile, report);
    }
    // A stored report can hold files the config has since stopped counting.
    return LineAgeLegend.groupedBy(userCode.domainOf, report);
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
