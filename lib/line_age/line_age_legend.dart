import 'package:material_ui/material_ui.dart';

import '../ui/workbench_action_accents.dart';
import 'line_age_analysis.dart';
import 'line_age_directory_groups.dart';
import 'line_age_repo_groups.dart';
import 'line_age_report.dart';

/// The groups a report's files are stacked by, one color each: repos in the
/// fleet, a repo's domains, or its directories.
class const LineAgeLegend({
  /// Largest groups first; [otherKey] last when used.
  required final List<String> orderedKeys,
  required final Map<String, Color> colors,
  required final Map<String, int> totalLinesByKey,
  required final String Function(String relativeFilePath) resolveKey,
}) {
  /// Holds the groups past [maxDistinctGroups], so colors stay tellable apart.
  static const otherKey = 'other';
  static const maxDistinctGroups = 20;

  static const _palette = <Color>[
    WorkbenchActionAccents.lineAge,
    Color(0xFF60A5FA),
    Color(0xFF2DD4BF),
    Color(0xFFF472B6),
    Color(0xFFFBBF24),
    Color(0xFF818CF8),
    Color(0xFF34D399),
    Color(0xFFFB923C),
    Color(0xFF22D3EE),
    Color(0xFFE879F9),
    Color(0xFFA3E635),
    Color(0xFFEF4444),
    Color(0xFF38BDF8),
    Color(0xFFFDE68A),
    Color(0xFFC084FC),
    Color(0xFF14B8A6),
    Color(0xFFFCA5A1),
    Color(0xFF84CC16),
    Color(0xFFD97706),
    Color(0xFF93C5FD),
  ];

  static const _otherColor = Color(0xFF64748B);

  /// Files [keyForFile] has no key for go under [otherKey].
  factory groupedBy(
    String? Function(String relativeFilePath) keyForFile,
    LineAgeReport report,
  ) {
    final linesByKey = <String, int>{};
    var otherTotal = 0;
    for (final entry in report.totalLinesByFile.entries) {
      final String? key = keyForFile(entry.key);
      if (key == null) {
        otherTotal += entry.value;
        continue;
      }
      linesByKey.update(
        key,
        (count) => count + entry.value,
        ifAbsent: () => entry.value,
      );
    }
    final ranked = linesByKey.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    final distinct = ranked.take(maxDistinctGroups).toList();
    for (final entry in ranked.skip(maxDistinctGroups)) {
      otherTotal += entry.value;
    }
    final distinctKeys = distinct.map((entry) => entry.key).toSet();
    return LineAgeLegend(
      orderedKeys: [...distinctKeys, if (otherTotal > 0) otherKey],
      colors: {
        for (final (index, key) in distinctKeys.indexed) key: _palette[index],
        if (otherTotal > 0) otherKey: _otherColor,
      },
      totalLinesByKey: {
        for (final entry in distinct) entry.key: entry.value,
        if (otherTotal > 0) otherKey: otherTotal,
      },
      resolveKey: (file) {
        final String? key = keyForFile(file);
        return key != null && distinctKeys.contains(key) ? key : otherKey;
      },
    );
  }

  Color colorForKey(String key) => colors[key] ?? _otherColor;

  Color colorForFile(String relativeFilePath) =>
      colorForKey(resolveKey(relativeFilePath));

  /// Group → lines in [month], keys in [orderedKeys] order.
  List<({String key, int lineCount})> stacksForMonth(LineAgeMonth month) {
    final counts = <String, int>{for (final key in orderedKeys) key: 0};
    for (final segment in month.segments) {
      final key = resolveKey(segment.file);
      counts[key] = (counts[key] ?? 0) + segment.lineCount;
    }
    return [
      for (final key in orderedKeys)
        if ((counts[key] ?? 0) > 0) (key: key, lineCount: counts[key]!),
    ];
  }
}

extension LineAgeAnalysisLegend on LineAgeAnalysis {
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
}
