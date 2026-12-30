import 'package:path/path.dart' as path;

import 'agent_progress.dart';

/// What a Claude Code session is doing now.
enum AgentState({required final String label}) {
  working(label: 'working'),
  waitingForAnswer(label: 'waiting for an answer'),

  /// Its turn is over and it asked nothing.
  finished(label: 'finished');

  bool get isUnfinished => this != finished;
}

/// What every open Claude Code session on the Mac is doing.
class const OpenAgents({
  /// Those working first, then waiting, then finished.
  required final List<AgentWork> agents,

  /// Why Workbench is not told what sessions change, so that a session listed
  /// without changes may still have some; null while it is told.
  final String? recordingProblem,
}) {
  factory fromJson(Map<String, dynamic> json) => OpenAgents(
    agents: [
      for (final agent in json['agents'] as List<dynamic>)
        AgentWork.fromJson(agent as Map<String, dynamic>),
    ],
    recordingProblem: json['recordingProblem'] as String?,
  );

  Map<String, Object?> toJson() => {
    'agents': [for (final agent in agents) agent.toJson()],
    'recordingProblem': recordingProblem,
  };
}

/// One open Claude Code session on the Mac and the uncommitted files it
/// changed. Free of Flutter: the command line reads it too.
class const AgentWork({
  required final String sessionId,

  /// The session's title.
  required final String name,
  required final AgentState state,

  /// Absolute paths on the Mac, sorted.
  required final List<String> changedFiles,

  /// Those of [changedFiles] it has asked to deploy and not touched since. It
  /// is done with them, whatever its [state].
  final List<String> readyFiles = const [],

  /// When it began working, asked, or finished; null when Claude Code does not
  /// say.
  final DateTime? stateSince,

  /// False when no tool call of it was ever noted. It may have changed files
  /// before notes were kept, so having no [changedFiles] proves nothing.
  final bool isRecorded = true,

  /// What its finished work waits for before it can be deployed.
  final List<AgentWait> waits = const [],
  final AgentProgress progress = const AgentProgress(),
}) {
  factory fromJson(Map<String, dynamic> json) => AgentWork(
    sessionId: json['sessionId'] as String,
    name: json['name'] as String,
    state: AgentState.values.byName(json['state'] as String),
    changedFiles: (json['changedFiles'] as List<dynamic>).cast<String>(),
    readyFiles: (json['readyFiles'] as List<dynamic>? ?? const [])
        .cast<String>(),
    stateSince: DateTime.tryParse(json['stateSince'] as String? ?? ''),
    isRecorded: json['isRecorded'] as bool,
    waits: [
      for (final wait in json['waits'] as List<dynamic>? ?? const [])
        AgentWait.fromJson(wait as Map<String, dynamic>),
    ],
    progress: AgentProgress.fromJson(
      json['progress'] as Map<String, dynamic>? ?? const {},
    ),
  );

  Map<String, Object?> toJson() => {
    'sessionId': sessionId,
    'name': name,
    'state': state.name,
    'changedFiles': changedFiles,
    'readyFiles': readyFiles,
    'stateSince': stateSince?.toUtc().toIso8601String(),
    'isRecorded': isRecorded,
    'waits': [for (final wait in waits) wait.toJson()],
    'progress': progress.toJson(),
  };

  String get fileCountCaption =>
      changedFiles.length == 1 ? '1 file' : '${changedFiles.length} files';

  /// [fileCountCaption], or why there are no files to count.
  String get changesCaption => changedFiles.isNotEmpty
      ? fileCountCaption
      : isRecorded
      ? 'no uncommitted changes'
      : 'no changes recorded';

  /// Whether [sessionId] has to wait for this session before it deploys what
  /// both changed.
  bool blocks(String sessionId) =>
      state.isUnfinished &&
      changedFiles.any((file) => !readyFiles.contains(file)) &&
      this.sessionId != sessionId;

  bool get isWaitingToShip => waits.isNotEmpty;

  AgentWork waitingFor(List<AgentWait> waits) => AgentWork(
    sessionId: sessionId,
    name: name,
    state: state,
    changedFiles: changedFiles,
    readyFiles: readyFiles,
    stateSince: stateSince,
    isRecorded: isRecorded,
    waits: waits,
    progress: progress,
  );

  /// Its work inside [folders] only; null when it changed nothing there.
  AgentWork? within(Iterable<String> folders) {
    final List<String> filesInside = [
      for (final file in changedFiles)
        if (folders.any((folder) => path.isWithin(folder, file))) file,
    ];
    if (filesInside.isEmpty) return null;
    return AgentWork(
      sessionId: sessionId,
      name: name,
      state: state,
      changedFiles: filesInside,
      readyFiles: [
        for (final file in filesInside)
          if (readyFiles.contains(file)) file,
      ],
      stateSince: stateSince,
      isRecorded: isRecorded,
      waits: waits,
      progress: progress,
    );
  }
}

/// Finished work that goes out once others are done with the same source.
class const AgentWait({
  /// Null when it waits for every session, whatever they change, and where the
  /// project is plain already.
  required final String? projectName,

  /// Never empty.
  required final List<WaitBlocker> blockers,
}) {
  factory fromJson(Map<String, dynamic> json) => AgentWait(
    projectName: json['projectName'] as String?,
    blockers: [
      for (final blocker in json['blockers'] as List<dynamic>)
        WaitBlocker.fromJson(blocker as Map<String, dynamic>),
    ],
  );

  Map<String, Object?> toJson() => {
    'projectName': projectName,
    'blockers': [for (final blocker in blockers) blocker.toJson()],
  };

  AgentWait of(String projectName) =>
      AgentWait(projectName: projectName, blockers: blockers);

  /// `workouts waits for “Fix sleep chart”, which needs your answer`.
  String get caption {
    final String blockerNames = [
      for (final blocker in blockers)
        blocker.state == AgentState.waitingForAnswer
            ? '“${blocker.name}”, which needs your answer'
            : '“${blocker.name}”',
    ].join(' and ');
    return projectName == null
        ? 'Waits for $blockerNames'
        : '$projectName waits for $blockerNames';
  }
}

/// An unfinished session that others wait for.
class const WaitBlocker({
  required final String name,
  required final AgentState state,
}) {
  factory fromJson(Map<String, dynamic> json) => WaitBlocker(
    name: json['name'] as String,
    state: AgentState.values.byName(json['state'] as String),
  );

  Map<String, Object?> toJson() => {'name': name, 'state': state.name};
}

extension UnfinishedAgentWork on Iterable<AgentWork> {
  /// Whom [sessionId] has to wait for before it ships what is in
  /// [builtFolders], or with null, anything at all. Null when for nobody.
  AgentWait? waitOf(
    String sessionId, {
    required List<String>? builtFolders,
    String? projectName,
  }) {
    final List<WaitBlocker> blockers = [
      for (final agent in this)
        if ((builtFolders == null ? agent : agent.within(builtFolders))?.blocks(
              sessionId,
            ) ??
            false)
          WaitBlocker(name: agent.name, state: agent.state),
    ];
    if (blockers.isEmpty) return null;
    return AgentWait(projectName: projectName, blockers: blockers);
  }

  /// The unfinished sessions with changes inside [folder], and only those
  /// changes.
  List<AgentWork> unfinishedIn(String folder) => [
    for (final agent in this)
      if (agent.state.isUnfinished) ?agent.within([folder]),
  ];
}
