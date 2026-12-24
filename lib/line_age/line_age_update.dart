import 'line_age_report.dart';

/// What the phone hears while the Mac measures one [LineAgeAnalysis].
sealed class const LineAgeUpdate() {
  factory fromJson(Map<String, dynamic> json) => switch (json['type']) {
    'progress' => LineAgeMeasuring(
      LineAgeProgress(
        completedFiles: json['completedFiles'] as int,
        totalFiles: json['totalFiles'] as int,
        currentRelativePath: json['currentRelativePath'] as String,
      ),
    ),
    'report' => LineAgeReported(
      report: LineAgeReport.fromJson(json['report'] as Map<String, dynamic>),
      isFinal: json['isFinal'] as bool,
      extraCaption: json['extraCaption'] as String?,
      domainByFile: (json['domainByFile'] as Map<String, dynamic>?)
          ?.cast<String, String>(),
    ),
    _ => LineAgeFailed(json['message'] as String),
  };

  Map<String, Object?> toJson();
}

class const LineAgeMeasuring(final LineAgeProgress progress)
    extends LineAgeUpdate {
  @override
  Map<String, Object?> toJson() => {
    'type': 'progress',
    'completedFiles': progress.completedFiles,
    'totalFiles': progress.totalFiles,
    'currentRelativePath': progress.currentRelativePath,
  };
}

class const LineAgeReported({
  required final LineAgeReport report,

  /// False for an earlier report shown while the Mac is still measuring.
  required final bool isFinal,

  /// As [LineAgeAnalysis.extraCaption] and [LineAgeAnalysis.domainByFile] say
  /// on the Mac, which can read the repos.
  required final String? extraCaption,
  required final Map<String, String>? domainByFile,
}) extends LineAgeUpdate {
  @override
  Map<String, Object?> toJson() => {
    'type': 'report',
    'report': report.toJson(),
    'isFinal': isFinal,
    'extraCaption': extraCaption,
    'domainByFile': domainByFile,
  };
}

class const LineAgeFailed(final String message) extends LineAgeUpdate {
  @override
  Map<String, Object?> toJson() => {'type': 'failed', 'message': message};
}
