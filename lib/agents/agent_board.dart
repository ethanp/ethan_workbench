import 'dart:typed_data';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:path/path.dart' as path;

import '../feedback/feedback_status_appearance.dart';
import '../feedback/received_feedback.dart';
import '../projects/workbench_project.dart';
import 'agent_work.dart';
import 'session_timeline.dart';

/// Where a session stands, in the order an app lists its sessions.
enum SessionStanding({required final String label}) {
  needsYou(label: 'needs you'),
  waitingToShip(label: 'waiting to ship'),
  working(label: 'working'),
  finished(label: 'finished');

  /// One that needs an answer counts as that even while its earlier work waits.
  /// Any other wait outranks the session's own state, which is finished or
  /// working depending only on how it waits.
  static SessionStanding of(AgentWork agent) => switch (agent.state) {
    AgentState.waitingForAnswer => needsYou,
    _ when agent.isWaitingToShip => waitingToShip,
    AgentState.working => working,
    AgentState.finished => finished,
  };
}

/// One session as the board shows it: what it was asked, and how far it is.
class const BoardSession({
  required final AgentWork agent,

  /// The feedback it has, the one it was started on first; empty for a session
  /// started by hand, or while the feedback is not loaded.
  required final List<ReceivedFeedback> asks,

  /// [AgentWork.waits] with other feedback sessions named by what was asked.
  required final List<AgentWait> waits,
}) {
  /// The ask it is still on, else the one it was started on.
  ReceivedFeedback? get ask =>
      asks
          .where((feedback) => feedback.status != FeedbackStatus.resolved)
          .firstOrNull ??
      asks.firstOrNull;

  SessionStanding get standing => SessionStanding.of(agent);

  String get title => ask?.headline ?? agent.name;

  SessionTimeline timelineAt(DateTime now) => SessionTimeline.of(agent, now);
}

/// The sessions working on one app.
class const BoardApp({
  required final String name,
  required final Uint8List? iconPngBytes,

  /// Null for changes in a repo that holds no app, and for a session that has
  /// not changed or been asked about one.
  required final WorkbenchProject? project,
  required final List<BoardSession> sessions,
}) {
  /// Whether what is in the app's source is on the devices; null when there is
  /// nothing to install or the Mac has not said.
  String? installCaption() {
    final WorkbenchProject? app = project;
    if (app == null || !app.isDeployable) return null;
    if (app.changedPlatforms.isNotEmpty) return 'Changed, not installed';
    final List<DateTime> installs = app.lastDeployedAt.values.nonNulls.toList();
    if (installs.isEmpty) return 'Not installed yet';
    final DateTime latest = installs.reduce((a, b) => a.isAfter(b) ? a : b);
    return 'Installed ${latest.relativeTimeAgo()}';
  }
}

/// Every open session, under the app it is changing. Apps with a session that
/// needs the owner come first.
class const AgentBoard(final List<BoardApp> apps) {
  factory of({
    required List<AgentWork> agents,
    required List<WorkbenchProject> projects,
    required String? Function(String projectPath) gitRootOf,
    required List<ReceivedFeedback> feedback,
  }) {
    final placement = _AppPlacement(projects, gitRootOf);
    final Map<AgentWork, List<ReceivedFeedback>> asksByAgent = {
      for (final agent in _withoutEarlierRounds(agents))
        agent: _asksOf(agent, feedback),
    };
    final Map<String, String> askedBySessionName = {
      for (final MapEntry(key: agent, value: asks) in asksByAgent.entries)
        if (asks.isNotEmpty) agent.name: asks.first.headline,
    };
    final sessionsByFolder = <String?, List<BoardSession>>{};
    for (final MapEntry(key: agent, value: asks) in asksByAgent.entries) {
      final session = BoardSession(
        agent: agent,
        asks: asks,
        waits: [
          for (final wait in agent.waits) wait.naming(askedBySessionName),
        ],
      );
      sessionsByFolder
          .putIfAbsent(placement.folderOf(session), () => [])
          .add(session);
    }
    for (final sessions in sessionsByFolder.values) {
      sessions.sort(_byStandingThenLatest);
    }
    return AgentBoard(
      [
        for (final MapEntry(key: folder, value: sessions)
            in sessionsByFolder.entries)
          placement.appIn(folder, sessions),
      ]..sort(
        (left, right) =>
            _byStandingThenLatest(left.sessions.first, right.sessions.first),
      ),
    );
  }

  Iterable<BoardSession> get sessions => apps.expand((app) => app.sessions);

  BoardSession? sessionWithId(String sessionId) => sessions
      .where((session) => session.agent.sessionId == sessionId)
      .firstOrNull;

  /// Each answer to a design review starts a new session on the same
  /// feedback. One that finished and was followed by another says nothing the
  /// later one does not, unless it left changes on the Mac.
  static List<AgentWork> _withoutEarlierRounds(List<AgentWork> agents) => [
    for (final agent in agents)
      if (agent.feedbackIdStart == null ||
          agent.state != AgentState.finished ||
          agent.changedFiles.isNotEmpty ||
          !agents.any(
            (other) =>
                other.name == agent.name &&
                other.sessionId != agent.sessionId &&
                (other.state != AgentState.finished ||
                    (other.stateSince?.isAfter(
                          agent.stateSince ?? DateTime(0),
                        ) ??
                        false)),
          ))
        agent,
  ];

  static List<ReceivedFeedback> _asksOf(
    AgentWork agent,
    List<ReceivedFeedback> feedback,
  ) {
    final String? idStart = agent.feedbackIdStart;
    if (idStart == null) return const [];
    final List<ReceivedFeedback> startedOn = feedback.whereL(
      (item) => item.id.startsWith(idStart),
    );
    if (startedOn.isEmpty) return const [];
    // Those given to it while it was at work name an item it already had.
    final Set<String> ids = {startedOn.first.id};
    return [
      startedOn.first,
      for (final item in feedback)
        if (item.sharedSession case final shared?
            when ids.contains(shared.feedbackId) && ids.add(item.id))
          item,
    ];
  }

  /// The latest change first; one without a time goes last.
  static int _byStandingThenLatest(BoardSession left, BoardSession right) {
    final int byStanding = left.standing.index.compareTo(right.standing.index);
    if (byStanding != 0) return byStanding;
    return (right.agent.stateSince?.millisecondsSinceEpoch ?? 0).compareTo(
      left.agent.stateSince?.millisecondsSinceEpoch ?? 0,
    );
  }
}

/// Which app's part of the board a session goes under, by folder on the Mac.
class _AppPlacement(
  final List<WorkbenchProject> projects,
  final String? Function(String projectPath) gitRootOf,
) {
  late final Map<String, WorkbenchProject?> _projectByFolder = {
    for (final project in projects) ?gitRootOf(project.path): null,
    for (final project in projects) project.path: project,
  };

  /// The app it was asked about; else the one it changed the most files of,
  /// an app that installs before a shared package. Null when it has neither.
  String? folderOf(BoardSession session) {
    final fileCounts = <String, int>{};
    for (final repoDiff in session.agent.repoDiffs) {
      for (final file in repoDiff.files) {
        fileCounts.update(
          _folderHolding(path.join(repoDiff.gitRoot, file.path)),
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    }
    if (session.ask case final ask?) {
      if (_folderAskedAbout(ask.app, fileCounts) case final asked?) {
        return asked;
      }
    }
    if (fileCounts.isEmpty) return null;
    int rankOf(String folder) =>
        (_projectByFolder[folder]?.isDeployable ?? false ? 1 << 20 : 0) +
        fileCounts[folder]!;
    return fileCounts.keys.reduce(
      (best, folder) => rankOf(folder) > rankOf(best) ? folder : best,
    );
  }

  /// Of several apps under the asked name, such as the two Viant ones, the one
  /// with the most changes.
  String? _folderAskedAbout(String app, Map<String, int> fileCounts) {
    final List<WorkbenchProject> asked = projects.whereL(
      (project) =>
          project.projectId == app || project.projectId.startsWith('$app/'),
    );
    if (asked.isEmpty) return null;
    return asked
        .reduce(
          (best, project) =>
              (fileCounts[project.path] ?? 0) > (fileCounts[best.path] ?? 0)
              ? project
              : best,
        )
        .path;
  }

  /// The innermost project holding [file], or its repo, or its own folder.
  String _folderHolding(String file) {
    var folder = path.dirname(file);
    for (final candidate in _projectByFolder.keys) {
      if (!path.isWithin(candidate, file)) continue;
      if (!_projectByFolder.containsKey(folder) ||
          candidate.length > folder.length) {
        folder = candidate;
      }
    }
    return folder;
  }

  BoardApp appIn(String? folder, List<BoardSession> sessions) {
    final WorkbenchProject? project = _projectByFolder[folder];
    return BoardApp(
      name:
          project?.name ??
          (folder == null ? 'No app yet' : path.basename(folder)),
      iconPngBytes: project?.iconPngBytes,
      project: project,
      sessions: sessions,
    );
  }
}
