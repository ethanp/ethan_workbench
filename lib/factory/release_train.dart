import '../version_skew/known_names.dart';

/// An item's session that has shipped and waits for the release train to take
/// it to main. One session may hold several items.
class const TrainRider({
  /// The first 8 characters of each of its items' ids.
  required final List<String> feedbackIds,
  required final DateTime queuedAt,

  /// The running train carries it; otherwise it waits for the next one.
  final bool isOnTrain = false,
});

/// How long something should take, in seconds: the 10th to the 90th percentile
/// of past runs at a load like now's (`lib/release_train/train_progress.dart`).
class const SecondsRange(final double low, final double high) {
  factory fromJson(Map<String, dynamic> json) => SecondsRange(
    (json['low'] as num).toDouble(),
    (json['high'] as num).toDouble(),
  );

  static SecondsRange? fromJsonOrNull(Object? json) =>
      json == null ? null : SecondsRange.fromJson(json as Map<String, dynamic>);

  static String secondsCaption(double seconds) {
    final int rounded = seconds.round();
    if (rounded < 60) return '${rounded}s';
    final int rest = rounded % 60;
    return rest == 0 ? '${rounded ~/ 60}m' : '${rounded ~/ 60}m ${rest}s';
  }

  /// `4–9s`, `45s–2m 10s`, or `4s` where both ends round to the same.
  String get caption {
    final String lowCaption = secondsCaption(low);
    final String highCaption = secondsCaption(high);
    if (lowCaption == highCaption) return highCaption;
    if (high.round() < 60) return '${low.round()}–$highCaption';
    return '$lowCaption–$highCaption';
  }
}

/// Where a check, or one of its test files, stands on the running train.
enum TrainTestState({required final String caption}) {
  waiting(caption: 'not started'),
  running(caption: 'running'),

  /// Failed, and being run alone to see whether it passes so.
  rerunning(caption: 'rerunning alone'),
  passed(caption: 'passed'),

  /// Failed, then passed alone.
  flaky(caption: 'flaky, passed alone'),
  failed(caption: 'failed'),

  /// What another version wrote and this one does not know.
  unknown(caption: 'unknown');

  bool get isOver => this == passed || this == flaky || this == failed;
}

/// One test file of a check, or the whole of a check that runs no test files.
class const TrainTest({
  /// By its path from the checked package, or the command of the check.
  required final String file,
  required final TrainTestState state,

  /// When it began; null while waiting.
  final DateTime? startedAt,

  /// What it took, once over.
  final double? seconds,

  /// Null with too little history to give one.
  final SecondsRange? range,

  /// How many past runs are kept of it.
  final int runs = 0,
}) {
  factory fromJson(Map<String, dynamic> json) => TrainTest(
    file: json['name'] as String,
    state: TrainTestState.values.namedOr(json['state'], .unknown),
    startedAt: json['startedAt'] == null
        ? null
        : DateTime.parse(json['startedAt'] as String),
    seconds: (json['seconds'] as num?)?.toDouble(),
    range: SecondsRange.fromJsonOrNull(json['range']),
    runs: json['runs'] as int,
  );

  /// Its name in the lists: `test/shelf_test.dart` is `shelf_test`.
  String get name => file
      .replaceFirst(RegExp('^test/'), '')
      .replaceFirst(RegExp(r'\.(dart|mjs)$'), '');

  /// [name] without its `_test` ending, for the phone.
  String get shortName => name.replaceFirst(RegExp(r'[_.]test$'), '');

  String get expectedCaption =>
      range?.caption ??
      'too little history ($runs ${runs == 1 ? 'run' : 'runs'})';

  Duration runningFor(DateTime now) =>
      startedAt == null ? Duration.zero : now.difference(startedAt!);
}

/// One check of the running train, which gets a lane of its own.
class const TrainStep({
  /// `analyze`, `test`, `smoke`, `node`, `build-macos` or `build-ios`.
  required final String kind,

  /// The package or script folder checked, by its path under the code root.
  required final String folder,
  required final TrainTestState state,
  required final List<TrainTest> tests,

  /// Null while the check has too little history to say.
  final SecondsRange? left,
}) {
  factory fromJson(Map<String, dynamic> json) => TrainStep(
    kind: json['kind'] as String,
    folder: json['folder'] as String,
    state: TrainTestState.values.namedOr(json['state'], .unknown),
    tests: (json['tests'] as List<dynamic>)
        .map((test) => TrainTest.fromJson(test as Map<String, dynamic>))
        .toList(),
    left: SecondsRange.fromJsonOrNull(json['left']),
  );

  String get id => '$kind $folder';

  String get _capitalizedFolderWords =>
      '${_folderWords.substring(0, 1).toUpperCase()}${_folderWords.substring(1)}';

  String get _folderWords => folder.split('/').last.replaceAll('_', ' ');

  List<TrainTest> testsIn(TrainTestState state) => [
    ...tests.where((test) => test.state == state),
  ];

  int get overCount => tests.where((test) => test.state.isOver).length;

  double get progress => tests.isEmpty ? 0 : overCount / tests.length;
}

/// The checks of the running train and how long they still take.
class const TrainProgress({
  required final List<TrainStep> steps,

  /// Until it lands; null while a check has too little history to say.
  final SecondsRange? left,
}) {
  factory fromJson(Map<String, dynamic> json) => TrainProgress(
    steps: (json['steps'] as List<dynamic>)
        .map((step) => TrainStep.fromJson(step as Map<String, dynamic>))
        .toList(),
    left: SecondsRange.fromJsonOrNull(json['left']),
  );

  bool get isLanding => steps.every((step) => step.state == .passed);

  String get landingCaption {
    if (isLanding) return 'landing';
    if (left == null) return 'no time yet: a check has too little history';
    if (left!.high < 1) return 'longer than past runs';
    return 'lands in ${left!.caption}';
  }

  /// `Analyze`, `App tests`, `Factory tests`: the package is named only where
  /// two checks of a sort would read the same.
  String nameOf(TrainStep step) {
    final bool isOnlyOfKind =
        steps.where((other) => other.kind == step.kind).length == 1;
    return switch (step.kind) {
      'analyze' => isOnlyOfKind ? 'Analyze' : 'Analyze ${step._folderWords}',
      'test' =>
        isOnlyOfKind ? 'App tests' : '${step._capitalizedFolderWords} tests',
      'smoke' => '${step._capitalizedFolderWords} smoke test',
      'node' => '${step._capitalizedFolderWords} tests',
      'build-macos' => '${step._capitalizedFolderWords} Mac build',
      _ => '${step._capitalizedFolderWords} iPhone build',
    };
  }

  /// The running check with the most left to do; with none running, the first
  /// that is not over, else the last.
  TrainStep? get currentStep =>
      steps
          .where((step) => step.state == .running)
          .fold<TrainStep?>(
            null,
            (fullest, step) =>
                fullest == null ||
                    step.tests.length - step.overCount >
                        fullest.tests.length - fullest.overCount
                ? step
                : fullest,
          ) ??
      steps.where((step) => !step.state.isOver).firstOrNull ??
      steps.lastOrNull;
}

/// The release train as its full view draws it.
class const TrainBoard({
  required final ReleaseTrain releaseTrain,

  /// The changes aboard the running train, and waiting for the next.
  required final List<String> aboardTitles,
  required final List<String> waitingTitles,

  /// The time this was read at.
  required final DateTime readAt,
}) {
  /// When the running train should land, or why none runs.
  String get caption {
    if (releaseTrain.startedAt == null) return 'none running';
    return releaseTrain.progress?.landingCaption ?? 'boarding';
  }
}

/// What the release train holds now, and how long trains take.
class const ReleaseTrain({
  final List<TrainRider> riders = const [],

  /// When the running train left; null while none runs.
  final DateTime? startedAt,

  /// The median of recent release trains that ran checks and landed; null before
  /// the first.
  final Duration? usual,

  /// How long a train with the running one's checks takes; null while none runs
  /// or when that cannot be said.
  final Duration? usualRunning,

  /// The same for the train that takes the riders waiting now.
  final Duration? usualNext,

  /// Null while none runs.
  final TrainProgress? progress,
}) {
  static Duration? _secondsOrNull(Object? seconds) =>
      seconds == null ? null : Duration(seconds: seconds as int);

  factory fromJson(Map<String, dynamic> json) => ReleaseTrain(
    riders: (json['riders'] as List<dynamic>)
        .map(
          (rider) => TrainRider(
            feedbackIds:
                ((rider as Map<String, dynamic>)['feedbackIds']
                        as List<dynamic>)
                    .cast<String>(),
            queuedAt: DateTime.parse(rider['queuedAt'] as String),
            isOnTrain: rider['isOnTrain'] as bool,
          ),
        )
        .toList(),
    startedAt: json['startedAt'] == null
        ? null
        : DateTime.parse(json['startedAt'] as String),
    usual: _secondsOrNull(json['usualSeconds']),
    usualRunning: _secondsOrNull(json['runningUsualSeconds']),
    usualNext: _secondsOrNull(json['nextUsualSeconds']),
    progress: json['progress'] == null
        ? null
        : TrainProgress.fromJson(json['progress'] as Map<String, dynamic>),
  );

  /// A train runs or changes wait for one.
  bool get isUnderWay => startedAt != null || riders.isNotEmpty;
}
