/// Maps fleet-prefixed files (`repo/lib/foo.dart`) into one color per repo.
abstract final class LineAgeRepoGroups() {
  /// First path segment — the repo name prefix from [LineAgeReport.acrossRepos].
  static String keyForFile(String relativeFilePath) {
    final normalized = relativeFilePath.replaceAll('\\', '/');
    final slash = normalized.indexOf('/');
    if (slash <= 0) return normalized;
    return normalized.substring(0, slash);
  }
}
