import 'package:ethan_utils/ethan_utils.dart';

import '../agents/agent_work.dart';
import '../commit/uncommitted_change_counts.dart';

/// Every repo the Mac's service knows, as the phone's project list shows them.
class const SourceReposSnapshot({
  required final List<SourceRepoSnapshot> repos,
  required final String fleetLineAgeSubtitle,

  /// The open sessions, with their uncommitted changes in any of [repos].
  required final List<AgentWork> agents,
}) {
  factory fromJson(Map<String, dynamic> json) => SourceReposSnapshot(
    repos: (json['repos'] as List<dynamic>).mapL(
      (repo) => SourceRepoSnapshot.fromJson(repo as Map<String, dynamic>),
    ),
    fleetLineAgeSubtitle: json['fleetLineAgeSubtitle'] as String,
    agents: (json['agents'] as List<dynamic>).mapL(
      (agent) => AgentWork.fromJson(agent as Map<String, dynamic>),
    ),
  );

  Map<String, Object?> toJson() => {
    'repos': repos.mapL((repo) => repo.toJson()),
    'fleetLineAgeSubtitle': fleetLineAgeSubtitle,
    'agents': agents.mapL((agent) => agent.toJson()),
  };
}

class const SourceRepoSnapshot({
  /// The only name the service takes a repo by.
  required final String repoId,

  /// Where it is on the Mac. For grouping projects; the service never reads a
  /// path sent back to it.
  required final String gitRoot,
  required final UncommittedChangeCounts? counts,
  required final String lineAgeSubtitle,
  required final List<SourceProjectSnapshot> projects,
}) {
  factory fromJson(Map<String, dynamic> json) => SourceRepoSnapshot(
    repoId: json['repoId'] as String,
    gitRoot: json['gitRoot'] as String,
    counts: _countsFrom(json['counts']),
    lineAgeSubtitle: json['lineAgeSubtitle'] as String,
    projects: (json['projects'] as List<dynamic>).mapL(
      (project) =>
          SourceProjectSnapshot.fromJson(project as Map<String, dynamic>),
    ),
  );

  Map<String, Object?> toJson() => {
    'repoId': repoId,
    'gitRoot': gitRoot,
    'counts': counts?.toJson(),
    'lineAgeSubtitle': lineAgeSubtitle,
    'projects': projects.mapL((project) => project.toJson()),
  };

  static UncommittedChangeCounts? _countsFrom(Object? json) =>
      json is Map<String, dynamic>
      ? UncommittedChangeCounts.fromJson(json)
      : null;
}

/// A listed project inside a repo, and the changes under its own folder.
class const SourceProjectSnapshot({
  required final String projectId,
  required final String path,
  required final UncommittedChangeCounts? counts,
}) {
  factory fromJson(Map<String, dynamic> json) => SourceProjectSnapshot(
    projectId: json['projectId'] as String,
    path: json['path'] as String,
    counts: SourceRepoSnapshot._countsFrom(json['counts']),
  );

  Map<String, Object?> toJson() => {
    'projectId': projectId,
    'path': path,
    'counts': counts?.toJson(),
  };
}
