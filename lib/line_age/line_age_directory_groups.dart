/// Maps files into directory groups, for a repo whose `line_age.yaml` does not
/// name its domains yet.
///
/// Uses the file's parent path, capped at three segments so feature and
/// service folders stay distinct (`lib/features/cardio`, `lib/services/repositories`)
/// without exploding into one color per leaf folder. The top-level `test/`
/// folder is the exception: all of it is one group, `test`.
abstract final class LineAgeDirectoryGroups() {
  /// Parent directory of [relativeFilePath], at most three path segments.
  static String keyForFile(String relativeFilePath) {
    final normalized = relativeFilePath.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    if (slash <= 0) return '(repo root)';
    final dir = normalized.substring(0, slash);
    final segments = dir.split('/');
    if (segments.first == 'test') return 'test';
    if (segments.length <= 3) return dir;
    return '${segments[0]}/${segments[1]}/${segments[2]}';
  }
}
