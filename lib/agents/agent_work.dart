import 'package:path/path.dart' as path;

import 'agent_progress.dart';
import '../version_skew/known_names.dart';

/// What a Claude Code session is doing now.
enum AgentState({required final String label}) {
  working(label: 'working'),
  waitingForAnswer(label: 'waiting for an answer'),

  /// Its turn is over and it asked nothing.
  finished(label: 'finished'),

  /// What another version wrote and this one does not know. Counts as
  /// unfinished, so that nothing ships over its changes.
  unknown(label: 'state unknown');

  bool get isUnfinished => this != finished;
}

/// What every open Claude Code session on the Mac is doing.
class const OpenAgents({
  /// Those working first, then waiting, then finished.
  required final List<AgentWork> agents,

  /// Why Workbench is not told what sessions change, so that a session listed
  /// without changes may still have some; null while it is told.
  final String? recordingProblem,

  /// The open sessions whose notes cannot all be read, also those that [agents]
  /// leaves out for having changed nothing where was asked.
  final List<IncompleteNotes> incompleteNotes = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => OpenAgents(
    agents: [
      for (final agent in json['agents'] as List<dynamic>)
        AgentWork.fromJson(agent as Map<String, dynamic>),
    ],
    recordingProblem: json['recordingProblem'] as String?,
    incompleteNotes: [
      for (final notes in json['incompleteNotes'] as List<dynamic>? ?? const [])
        IncompleteNotes.fromJson(notes as Map<String, dynamic>),
    ],
  );

  Map<String, Object?> toJson() => {
    'agents': [for (final agent in agents) agent.toJson()],
    'recordingProblem': recordingProblem,
    'incompleteNotes': [for (final notes in incompleteNotes) notes.toJson()],
  };

  OpenAgents withAgents(List<AgentWork> agents) => OpenAgents(
    agents: agents,
    recordingProblem: recordingProblem,
    incompleteNotes: incompleteNotes,
  );

  /// Why it cannot be told that every session but [sessionId] is done with its
  /// changes, when none is known to be unfinished; null when it can.
  String? reasonOthersMayBeUnfinished(String? sessionId) =>
      recordingProblem ??
      incompleteNotes
          .where(
            (notes) =>
                notes.lacksChanges &&
                notes.state.isUnfinished &&
                notes.sessionId != sessionId,
          )
          .firstOrNull
          ?.caption;
}

/// An open session with notes that cannot be read, and so what is missing of it.
class const IncompleteNotes({
  required final String sessionId,
  required final String sessionName,
  required final AgentState state,

  /// Whether it may have changed more files than are listed.
  required final bool lacksChanges,

  /// Whether its checklist, tests, commits and installs may be out of date.
  required final bool lacksProgress,
}) {
  factory fromJson(Map<String, dynamic> json) => IncompleteNotes(
    sessionId: json['sessionId'] as String,
    sessionName: json['sessionName'] as String,
    state: AgentState.values.namedOr(json['state'], .unknown),
    lacksChanges: json['lacksChanges'] as bool,
    lacksProgress: json['lacksProgress'] as bool,
  );

  Map<String, Object?> toJson() => {
    'sessionId': sessionId,
    'sessionName': sessionName,
    'state': state.name,
    'lacksChanges': lacksChanges,
    'lacksProgress': lacksProgress,
  };

  String get caption => captionNaming(sessionName);

  /// [caption] with the session called [name].
  String captionNaming(String name) => [
    if (lacksChanges)
      'Some notes of what “$name” changed cannot be read, so it may have '
          'changed more files than are listed.',
    if (lacksProgress)
      'Some notes of how far “$name” is cannot be read, so its checklist, '
          'tests, commits and installs may be out of date.',
  ].join(' ');
}

/// One open Claude Code session on the Mac and the uncommitted files it
/// changed. Free of Flutter: the command line reads it too.
class const AgentWork({
  required final String sessionId,

  /// The session's title.
  required final String name,
  required final AgentState state,

  /// Absolute paths on the Mac, sorted: what it changed in the checkouts under
  /// Active/, which is what deploys and commits build. Work in its own copy of
  /// the code is only in [repoDiffs].
  required final List<String> changedFiles,

  /// What it changed in each repo, in the checkout it works in.
  final List<SessionRepoDiff> repoDiffs = const [],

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
    state: AgentState.values.namedOr(json['state'], .unknown),
    changedFiles: (json['changedFiles'] as List<dynamic>).cast<String>(),
    repoDiffs: [
      for (final repoDiff in json['repoDiffs'] as List<dynamic>? ?? const [])
        SessionRepoDiff.fromJson(repoDiff as Map<String, dynamic>),
    ],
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
    'repoDiffs': [for (final repoDiff in repoDiffs) repoDiff.toJson()],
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

  String? get feedbackIdStart => feedbackIdStartIn(name);

  /// The first 8 characters of the feedback a session was started on, from the
  /// title the feedback service gave it; null for any other title.
  static String? feedbackIdStartIn(String sessionName) =>
      RegExp(r'^Feedback ([0-9a-f]{8})$').firstMatch(sessionName)?.group(1);

  int get addedLineCount =>
      repoDiffs.fold(0, (sum, repoDiff) => sum + repoDiff.addedLineCount);

  int get removedLineCount =>
      repoDiffs.fold(0, (sum, repoDiff) => sum + repoDiff.removedLineCount);

  int get diffFileCount =>
      repoDiffs.fold(0, (sum, repoDiff) => sum + repoDiff.files.length);

  /// Whether [sessionId] has to wait for this session before it deploys what
  /// both changed.
  bool blocks(String? sessionId) =>
      state.isUnfinished &&
      changedFiles.any((file) => !readyFiles.contains(file)) &&
      this.sessionId != sessionId;

  bool get isWaitingToShip => waits.isNotEmpty;

  /// Whether the Agents tab lists it. Feedback already shows a session started
  /// on feedback, so one of those is listed only for what it means to others:
  /// uncommitted changes on the Mac, or work waiting to ship.
  bool get isListedInAgents =>
      isWaitingToShip ||
      changedFiles.isNotEmpty ||
      (feedbackIdStart == null && state.isUnfinished);

  AgentWork waitingFor(List<AgentWait> waits) =>
      _with(waits: waits, progress: progress);

  AgentWork showing(AgentProgress progress) =>
      _with(waits: waits, progress: progress);

  AgentWork _with({
    required List<AgentWait> waits,
    required AgentProgress progress,
  }) => AgentWork(
    sessionId: sessionId,
    name: name,
    state: state,
    changedFiles: changedFiles,
    repoDiffs: repoDiffs,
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
      repoDiffs: [for (final repoDiff in repoDiffs) ?repoDiff.within(folders)],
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

/// What one session changed in one repo: in the checkout under Active/, or in
/// the copy of it that the session works in.
class const SessionRepoDiff({
  /// The repo's folder under Active/ on the Mac.
  required final String gitRoot,

  /// Where the changed files are: [gitRoot], or the session's copy of it.
  required final String checkout,

  /// The commit the changes are read against.
  required final String base,
  required final List<SessionFileChange> files,
}) {
  factory fromJson(Map<String, dynamic> json) => SessionRepoDiff(
    gitRoot: json['gitRoot'] as String,
    checkout: json['checkout'] as String,
    base: json['base'] as String,
    files: [
      for (final file in json['files'] as List<dynamic>)
        SessionFileChange.fromJson(file as Map<String, dynamic>),
    ],
  );

  Map<String, Object?> toJson() => {
    'gitRoot': gitRoot,
    'checkout': checkout,
    'base': base,
    'files': [for (final file in files) file.toJson()],
  };

  String get repoName => path.basename(gitRoot);

  /// Only its files inside [folders], which are under Active/; null when none
  /// is.
  SessionRepoDiff? within(Iterable<String> folders) {
    final List<SessionFileChange> filesInside = [
      for (final file in files)
        if (folders.any(
          (folder) => path.isWithin(folder, path.join(gitRoot, file.path)),
        ))
          file,
    ];
    if (filesInside.isEmpty) return null;
    return SessionRepoDiff(
      gitRoot: gitRoot,
      checkout: checkout,
      base: base,
      files: filesInside,
    );
  }

  bool get isInCopy => checkout != gitRoot;

  int get addedLineCount => files.fold(0, (sum, file) => sum + file.added);

  int get removedLineCount => files.fold(0, (sum, file) => sum + file.removed);
}

class const SessionFileChange({
  /// Relative to the repo.
  required final String path,
  required final int added,
  required final int removed,
  final bool isNew = false,
}) {
  factory fromJson(Map<String, dynamic> json) => SessionFileChange(
    path: json['path'] as String,
    added: json['added'] as int,
    removed: json['removed'] as int,
    isNew: json['isNew'] as bool,
  );

  Map<String, Object?> toJson() => {
    'path': path,
    'added': added,
    'removed': removed,
    'isNew': isNew,
  };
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

  /// With each blocker whose title is a key of [nameByTitle] called that.
  AgentWait naming(Map<String, String> nameByTitle) => AgentWait(
    projectName: projectName,
    blockers: [
      for (final blocker in blockers)
        WaitBlocker(
          name: nameByTitle[blocker.name] ?? blocker.name,
          state: blocker.state,
        ),
    ],
  );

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
    state: AgentState.values.namedOr(json['state'], .unknown),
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
