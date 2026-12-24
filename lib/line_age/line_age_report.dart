import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';

import 'source_language.dart';

/// Progress while measuring last-touched months.
class const LineAgeProgress({
  required final int completedFiles,
  required final int totalFiles,
  required final String currentRelativePath,
}) {
  double get fraction => totalFiles == 0 ? 0 : completedFiles / totalFiles;
}

/// One file's contribution within a month bar.
class const LineAgeSegment({
  required final String file,
  required final int lineCount,
}) {
  Map<String, Object?> toJson() => {'file': file, 'lineCount': lineCount};

  factory fromJson(Map<String, dynamic> json) {
    return LineAgeSegment(
      file: json['file'] as String,
      lineCount: json['lineCount'] as int,
    );
  }
}

/// All file segments for a single YYYY-MM last-touched bucket.
class const LineAgeMonth({
  required final String month,
  required final int totalLines,
  required final List<LineAgeSegment> segments,
}) {
  static const _shortMonthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  int? get year => _yearMonthPart(0, 4);

  int? get monthNumber => _yearMonthPart(5, 7);

  int? _yearMonthPart(int start, int end) {
    if (month.length < 7 || month[4] != '-') return null;
    return int.tryParse(month.substring(start, end));
  }

  /// Axis tick without the year (`Feb`). Raw [month] if the key is malformed.
  String get shortMonthName {
    final number = monthNumber;
    if (number == null || number < 1 || number > 12) return month;
    return _shortMonthNames[number - 1];
  }

  /// Axis tick that adds the two-digit year unless the month is in the
  /// current year (`Feb` this year, `Feb '25` before it).
  String get shortMonthNameOmittingCurrentYear {
    final monthYear = year;
    if (monthYear == null || monthYear == clock.now().year) {
      return shortMonthName;
    }
    final twoDigitYear = (monthYear % 100).toString().padLeft(2, '0');
    return "$shortMonthName '$twoDigitYear";
  }

  bool get isEmpty => totalLines == 0;

  factory empty(String month) =>
      LineAgeMonth(month: month, totalLines: 0, segments: const []);

  /// Inclusive YYYY-MM keys from [start] to [end]. Malformed keys stay as given.
  static List<String> keysFromTo(String start, String end) {
    final startMonth = LineAgeMonth.empty(start);
    final endMonth = LineAgeMonth.empty(end);
    if (startMonth.year == null ||
        startMonth.monthNumber == null ||
        endMonth.year == null ||
        endMonth.monthNumber == null) {
      return [start, if (end != start) end];
    }
    final keys = <String>[];
    var cursor = DateTime(startMonth.year!, startMonth.monthNumber!);
    final last = DateTime(endMonth.year!, endMonth.monthNumber!);
    while (!cursor.isAfter(last)) {
      keys.add(cursor.yearMonthKey);
      cursor = DateTime(cursor.year, cursor.month + 1);
    }
    return keys;
  }

  static String laterYearMonth(String left, String right) =>
      left.compareTo(right) >= 0 ? left : right;

  Map<String, Object?> toJson() => {
    'month': month,
    'totalLines': totalLines,
    'segments': segments.mapL((segment) => segment.toJson()),
  };

  factory fromJson(Map<String, dynamic> json) {
    return LineAgeMonth(
      month: json['month'] as String,
      totalLines: json['totalLines'] as int,
      segments: (json['segments'] as List<dynamic>).mapL(
        (segment) => LineAgeSegment.fromJson(segment as Map<String, dynamic>),
      ),
    );
  }
}

/// Contiguous months that share a calendar year — one x-axis year section.
class const LineAgeYearBand({
  required final int year,
  required final int firstMonthIndex,
  required final int lastMonthIndex,
});

/// Inclusive YYYY-MM range a [LineAgeReport]'s charts are narrowed to.
class const LineAgeMonthWindow({
  required final String firstMonth,
  required final String lastMonth,
}) {
  bool contains(String yearMonth) =>
      yearMonth.compareTo(firstMonth) >= 0 &&
      yearMonth.compareTo(lastMonth) <= 0;

  @override
  bool operator ==(Object other) =>
      other is LineAgeMonthWindow &&
      other.firstMonth == firstMonth &&
      other.lastMonth == lastMonth;

  @override
  int get hashCode => Object.hash(firstMonth, lastMonth);
}

/// Project source line counts keyed by YYYY-MM (month-end, or as of today).
class const ProjectSizeByMonth({
  final Map<String, int> linesByYearMonth = const {},
}) {
  int? at(String yearMonth) => linesByYearMonth[yearMonth];

  ProjectSizeByMonth within(LineAgeMonthWindow monthWindow) =>
      ProjectSizeByMonth(
        linesByYearMonth: {
          for (final entry in linesByYearMonth.entries)
            if (monthWindow.contains(entry.key)) entry.key: entry.value,
        },
      );

  /// Only the months strictly before [yearMonth] (YYYY-MM keys sort by date).
  ProjectSizeByMonth monthsBefore(String yearMonth) => ProjectSizeByMonth(
    linesByYearMonth: {
      for (final entry in linesByYearMonth.entries)
        if (entry.key.compareTo(yearMonth) < 0) entry.key: entry.value,
    },
  );

  int get peak {
    if (linesByYearMonth.isEmpty) return 0;
    return linesByYearMonth.values.reduce(
      (left, right) => left > right ? left : right,
    );
  }

  Map<String, Object?> toJson() => {
    for (final entry in linesByYearMonth.entries) entry.key: entry.value,
  };

  factory fromJson(Object? json) {
    if (json is! Map) return const ProjectSizeByMonth();
    return ProjectSizeByMonth(
      linesByYearMonth: {
        for (final entry in json.entries)
          entry.key.toString(): (entry.value as num).toInt(),
      },
    );
  }
}

/// Full stacked histogram plus project size through the same months.
class const LineAgeReport({
  required final String repoName,
  required final List<LineAgeMonth> months,

  /// Relative path → current line count, ordered largest-first.
  required final Map<String, int> totalLinesByFile,
  required final int totalLines,
  required final int fileCount,
  final ProjectSizeByMonth projectSizeByMonth = const ProjectSizeByMonth(),

  /// Each repo's own project size, keyed by repo name. Only a fleet report
  /// ([acrossRepos]) has it; [projectSizeByMonth] is their sum.
  final Map<String, ProjectSizeByMonth> projectSizeByRepo = const {},

  /// Set by [within]: the timeline is exactly these months.
  final LineAgeMonthWindow? monthWindow,
}) {
  static const _maxCaptionLanguages = 4;

  /// Each language's share of the lines, largest first (`Dart 96% · SQL 4%`).
  /// Null for a report in one language.
  String? get languageSharesCaption {
    final linesByLanguage = <String, int>{};
    for (final entry in totalLinesByFile.entries) {
      linesByLanguage.update(
        SourceLanguage.of(entry.key)?.label ?? 'Other',
        (count) => count + entry.value,
        ifAbsent: () => entry.value,
      );
    }
    if (linesByLanguage.length < 2) return null;
    final ranked = linesByLanguage.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    return ranked
        .take(_maxCaptionLanguages)
        .map((entry) {
          final percent = (entry.value / totalLines * 100).round();
          return '${entry.key} ${percent == 0 ? '<1' : percent}%';
        })
        .join(' · ');
  }

  List<String> get filesByTotalLines => totalLinesByFile.keys.toList();

  /// Relative path → last-touched month → line count.
  Map<String, Map<String, int>> get lastTouchedLinesByFile {
    final linesByFile = <String, Map<String, int>>{};
    for (final month in months) {
      for (final segment in month.segments) {
        linesByFile.putIfAbsent(segment.file, () => {})[month.month] =
            segment.lineCount;
      }
    }
    return linesByFile;
  }

  /// First last-touched month through the later of last last-touched and
  /// today, or exactly [monthWindow] once narrowed by [within].
  List<LineAgeMonth> get timelineMonths {
    final byKey = {for (final month in months) month.month: month};
    final LineAgeMonthWindow? window = monthWindow ?? fullTimelineWindow;
    if (window == null) return const [];
    return LineAgeMonth.keysFromTo(
      window.firstMonth,
      window.lastMonth,
    ).mapL((key) => byKey[key] ?? LineAgeMonth.empty(key));
  }

  /// First last-touched month through the later of last last-touched and
  /// today; null with no months.
  LineAgeMonthWindow? get fullTimelineWindow {
    if (months.isEmpty) return null;
    final sortedKeys = months.map((month) => month.month).toList()..sort();
    return LineAgeMonthWindow(
      firstMonth: sortedKeys.first,
      lastMonth: LineAgeMonth.laterYearMonth(
        sortedKeys.last,
        clock.now().yearMonthKey,
      ),
    );
  }

  /// Only [window]'s months, for charts narrowed by the range scrubber.
  /// File totals stay whole so legend colors do not shift.
  LineAgeReport within(LineAgeMonthWindow window) {
    return LineAgeReport(
      repoName: repoName,
      months: months.whereL((month) => window.contains(month.month)),
      totalLinesByFile: totalLinesByFile,
      totalLines: totalLines,
      fileCount: fileCount,
      projectSizeByMonth: projectSizeByMonth.within(window),
      projectSizeByRepo: {
        for (final entry in projectSizeByRepo.entries)
          entry.key: entry.value.within(window),
      },
      monthWindow: window,
    );
  }

  /// Year sections on [timelineMonths], for x-axis grouping.
  List<LineAgeYearBand> get yearBands {
    final timeline = timelineMonths;
    if (timeline.isEmpty) return const [];
    final bands = <LineAgeYearBand>[];
    var bandStart = 0;
    var bandYear = timeline.first.year;
    for (var monthIndex = 1; monthIndex < timeline.length; monthIndex++) {
      final year = timeline[monthIndex].year;
      if (year == bandYear) continue;
      if (bandYear != null) {
        bands.add(
          LineAgeYearBand(
            year: bandYear,
            firstMonthIndex: bandStart,
            lastMonthIndex: monthIndex - 1,
          ),
        );
      }
      bandStart = monthIndex;
      bandYear = year;
    }
    if (bandYear != null) {
      bands.add(
        LineAgeYearBand(
          year: bandYear,
          firstMonthIndex: bandStart,
          lastMonthIndex: timeline.length - 1,
        ),
      );
    }
    return bands;
  }

  LineAgeReport withProjectSize(ProjectSizeByMonth projectSizeByMonth) {
    return LineAgeReport(
      repoName: repoName,
      months: months,
      totalLinesByFile: totalLinesByFile,
      totalLines: totalLines,
      fileCount: fileCount,
      projectSizeByMonth: projectSizeByMonth,
      projectSizeByRepo: projectSizeByRepo,
      monthWindow: monthWindow,
    );
  }

  Map<String, Object?> toJson() => {
    'repoName': repoName,
    'totalLines': totalLines,
    'fileCount': fileCount,
    'totalLinesByFile': totalLinesByFile,
    'months': months.mapL((month) => month.toJson()),
    'projectSizeByMonth': projectSizeByMonth.toJson(),
    if (projectSizeByRepo.isNotEmpty)
      'projectSizeByRepo': {
        for (final entry in projectSizeByRepo.entries)
          entry.key: entry.value.toJson(),
      },
  };

  factory fromJson(Map<String, dynamic> json) {
    return LineAgeReport(
      repoName: json['repoName'] as String,
      totalLines: json['totalLines'] as int,
      fileCount: json['fileCount'] as int,
      totalLinesByFile: {
        for (final entry
            in (json['totalLinesByFile'] as Map<String, dynamic>).entries)
          entry.key: entry.value as int,
      },
      months: (json['months'] as List<dynamic>).mapL(
        (month) => LineAgeMonth.fromJson(month as Map<String, dynamic>),
      ),
      projectSizeByMonth: ProjectSizeByMonth.fromJson(
        json['projectSizeByMonth'],
      ),
      projectSizeByRepo: {
        for (final entry
            in (json['projectSizeByRepo'] as Map<String, dynamic>? ?? const {})
                .entries)
          entry.key: ProjectSizeByMonth.fromJson(entry.value),
      },
    );
  }

  static const flutterFleetName = 'Flutter';

  /// One report for a Flutter fleet: files prefixed with each [repoName].
  factory acrossRepos(List<LineAgeReport> reports) {
    if (reports.isEmpty) {
      return const LineAgeReport(
        repoName: flutterFleetName,
        months: [],
        totalLinesByFile: {},
        totalLines: 0,
        fileCount: 0,
      );
    }
    return LineAgeReport(
      repoName: flutterFleetName,
      months: _monthsAcrossRepos(reports),
      totalLinesByFile: _prefixedTotalsByFile(reports),
      totalLines: reports.fold(0, (sum, report) => sum + report.totalLines),
      fileCount: reports.fold(0, (sum, report) => sum + report.fileCount),
      projectSizeByMonth: _summedProjectSize(reports),
      projectSizeByRepo: {
        for (final report in reports)
          report.repoName: report.projectSizeByMonth,
      },
    );
  }

  static String _prefixedFile(String repoName, String relativeFilePath) =>
      '$repoName/$relativeFilePath';

  static List<LineAgeMonth> _monthsAcrossRepos(List<LineAgeReport> reports) {
    final segmentsByMonth = <String, List<LineAgeSegment>>{};
    final totalsByMonth = <String, int>{};
    for (final report in reports) {
      for (final month in report.months) {
        totalsByMonth.update(
          month.month,
          (count) => count + month.totalLines,
          ifAbsent: () => month.totalLines,
        );
        segmentsByMonth
            .putIfAbsent(month.month, () => [])
            .addAll(
              month.segments.mapL(
                (segment) => LineAgeSegment(
                  file: _prefixedFile(report.repoName, segment.file),
                  lineCount: segment.lineCount,
                ),
              ),
            );
      }
    }
    final monthKeys = totalsByMonth.keys.toList()..sort();
    return monthKeys.mapL(
      (month) => LineAgeMonth(
        month: month,
        totalLines: totalsByMonth[month]!,
        segments: segmentsByMonth[month]!,
      ),
    );
  }

  static Map<String, int> _prefixedTotalsByFile(List<LineAgeReport> reports) {
    final totals = <String, int>{
      for (final report in reports)
        for (final entry in report.totalLinesByFile.entries)
          _prefixedFile(report.repoName, entry.key): entry.value,
    };
    final ranked = totals.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    return {for (final entry in ranked) entry.key: entry.value};
  }

  static ProjectSizeByMonth _summedProjectSize(List<LineAgeReport> reports) {
    final linesByYearMonth = <String, int>{};
    for (final report in reports) {
      for (final entry in report.projectSizeByMonth.linesByYearMonth.entries) {
        linesByYearMonth.update(
          entry.key,
          (count) => count + entry.value,
          ifAbsent: () => entry.value,
        );
      }
    }
    return ProjectSizeByMonth(linesByYearMonth: linesByYearMonth);
  }
}
