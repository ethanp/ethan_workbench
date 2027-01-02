import '../version_skew/known_names.dart';

enum AssignmentState() {
  pending,
  inProgress,
  blocked,
  handoffSubmitted,
  accepted,

  /// What another version wrote and this one does not know.
  unknown,
}

class const ImplementationAssignment({
  required final String id,
  required final String title,
  required final String track,
  required final List<String> prerequisites,
  final AssignmentState state = AssignmentState.pending,
  final String? sessionId,
  final String? owner,
  final String? revision,
  final String? note,
  final bool needsOwner = false,
  final String? reportedTests,
  final String? verifiedTests,
  final List<String> deployJobIds = const [],
}) {
  factory fromJson(Map<String, dynamic> json) {
    return ImplementationAssignment(
      id: json['id'] as String,
      title: json['title'] as String,
      track: json['track'] as String,
      prerequisites: (json['prerequisites'] as List<dynamic>).cast<String>(),
      state: AssignmentState.values.namedOr(json['state'], .unknown),
      sessionId: json['sessionId'] as String?,
      owner: json['owner'] as String?,
      revision: json['revision'] as String?,
      note: json['note'] as String?,
      needsOwner: json['needsOwner'] as bool? ?? false,
      reportedTests: json['reportedTests'] as String?,
      verifiedTests: json['verifiedTests'] as String?,
      deployJobIds: (json['deployJobIds'] as List<dynamic>? ?? const [])
          .cast<String>(),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'track': track,
    'prerequisites': prerequisites,
    'state': state.name,
    'sessionId': sessionId,
    'owner': owner,
    'revision': revision,
    'note': note,
    'needsOwner': needsOwner,
    'reportedTests': reportedTests,
    'verifiedTests': verifiedTests,
    'deployJobIds': deployJobIds,
  };
}

class const ImplementationPlan({
  required final String id,
  required final String title,
  required final String objective,
  required final String documentPath,
  required final int revision,
  required final DateTime updatedAt,
  required final List<ImplementationAssignment> assignments,
}) {
  factory fromJson(Map<String, dynamic> json) {
    return ImplementationPlan(
      id: json['id'] as String,
      title: json['title'] as String,
      objective: json['objective'] as String,
      documentPath: json['documentPath'] as String,
      revision: json['revision'] as int,
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      assignments: [
        for (final assignment in json['assignments'] as List<dynamic>)
          ImplementationAssignment.fromJson(assignment as Map<String, dynamic>),
      ],
    );
  }

  List<String> outstandingPrerequisites(ImplementationAssignment assignment) {
    return [
      for (final id in assignment.prerequisites)
        if (!assignments.any(
          (item) => item.id == id && item.state == AssignmentState.accepted,
        ))
          id,
    ];
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'objective': objective,
    'documentPath': documentPath,
    'revision': revision,
    'updatedAt': updatedAt.toIso8601String(),
    'assignments': [for (final assignment in assignments) assignment.toJson()],
  };
}
