import 'package:ethan_utils/ethan_utils.dart';

/// Who a set of the factory's processes belongs to, and what it takes.
class const FactoryOwner({
  required final String id,
  required final String name,
  required final bool isStoppable,
  required final int processCount,
  required final int cpuPercent,
  required final int memoryMB,
}) {
  factory fromJson(Map<String, dynamic> json) => FactoryOwner(
    id: json['id'] as String,
    name: json['name'] as String,
    isStoppable: json['stoppable'] as bool,
    processCount: json['processCount'] as int,
    cpuPercent: json['cpuPercent'] as int,
    memoryMB: json['memoryMB'] as int,
  );
}

/// An item's session that has shipped and waits for the release train to take
/// it to main. One session may hold several items.
class const TrainRider({
  /// The first 8 characters of each of its items' ids.
  required final List<String> feedbackIds,
  required final DateTime queuedAt,

  /// The running train carries it; otherwise it waits for the next one.
  final bool isOnTrain = false,
});

/// A session's test run through the timing script, which either holds one of
/// the test slots or waits for one.
class const TestRun({
  /// The first 8 characters of each of its items' ids; empty for a session you
  /// started.
  required final List<String> feedbackIds,
  required final bool isWaiting,
});

/// What a [FactoryReport.utilizationPercent] means for the work. Over 200 is
/// also where a test run's time stops counting.
enum UtilizationZone({
  required final int abovePercent,
  required final String rangeCaption,
}) {
  spare(abovePercent: 0, rangeCaption: 'under 100%'),
  target(abovePercent: 100, rangeCaption: '100–200%'),
  overloaded(abovePercent: 200, rangeCaption: '200%+'),
}

/// What `factory status --json` reports.
class const FactoryReport({
  required final bool isPaused,
  required final String? holdReason,
  required final List<String> warnings,

  /// Processes running or waiting for a core, averaged over the past minute.
  required final double load,
  required final int coreCount,
  required final int freeDiskGB,
  required final int? gpuPercent,

  /// `WindowServer 12%`, heaviest first.
  required final List<String> gpuApps,
  required final List<FactoryOwner> owners,
  required final List<String> bootedSimulators,
  final List<TrainRider> trainRiders = const [],
  final List<TestRun> testRuns = const [],

  /// When the running release train left; null while none runs.
  final DateTime? trainStartedAt,

  /// The median of recent release trains that ran checks and landed; null before
  /// the first.
  final Duration? usualTrain,

  /// How long a train with the running one's checks takes; null while none runs
  /// or when that cannot be said.
  final Duration? usualRunningTrain,

  /// The same for the train that takes the riders waiting now.
  final Duration? usualNextTrain,
  final int feedbackSessionLimit = 4,
  final int testSlotCount = 2,
}) {
  /// The processor's load as a percentage of its cores: 100 is every core busy
  /// with nothing waiting.
  int get utilizationPercent => (load * 100 / coreCount).round();

  int get takenTestSlotCount =>
      testRuns.where((testRun) => !testRun.isWaiting).length;

  UtilizationZone get utilizationZone => UtilizationZone.values.lastWhere(
    (zone) => load * 100 / coreCount > zone.abovePercent,
    orElse: () => UtilizationZone.spare,
  );

  static Duration? _secondsOrNull(Object? seconds) =>
      seconds == null ? null : Duration(seconds: seconds as int);

  factory fromJson(Map<String, dynamic> json) {
    final gpu = json['gpu'] as Map<String, dynamic>;
    final train = json['releaseTrain'] as Map<String, dynamic>;
    final limits = json['limits'] as Map<String, dynamic>;
    return FactoryReport(
      isPaused: json['isPaused'] as bool,
      holdReason: json['holdReason'] as String?,
      warnings: (json['warnings'] as List<dynamic>).cast<String>(),
      load: (json['load'] as num).toDouble(),
      coreCount: json['coreCount'] as int,
      trainRiders: (train['riders'] as List<dynamic>).mapL(
        (rider) => TrainRider(
          feedbackIds:
              ((rider as Map<String, dynamic>)['feedbackIds'] as List<dynamic>)
                  .cast<String>(),
          queuedAt: DateTime.parse(rider['queuedAt'] as String),
          isOnTrain: rider['isOnTrain'] as bool,
        ),
      ),
      trainStartedAt: train['startedAt'] == null
          ? null
          : DateTime.parse(train['startedAt'] as String),
      testRuns: (json['testRuns'] as List<dynamic>).mapL(
        (testRun) => TestRun(
          feedbackIds:
              ((testRun as Map<String, dynamic>)['feedbackIds']
                      as List<dynamic>)
                  .cast<String>(),
          isWaiting: testRun['isWaiting'] as bool,
        ),
      ),
      usualTrain: _secondsOrNull(train['usualSeconds']),
      usualRunningTrain: _secondsOrNull(train['runningUsualSeconds']),
      usualNextTrain: _secondsOrNull(train['nextUsualSeconds']),
      feedbackSessionLimit: limits['workingFeedbackSessions'] as int,
      testSlotCount: limits['testRunsAtOnce'] as int,
      freeDiskGB: json['freeDiskGB'] as int,
      gpuPercent: gpu['devicePercent'] as int?,
      gpuApps: (gpu['apps'] as List<dynamic>).mapL(
        (app) => '${(app as Map<String, dynamic>)['name']} ${app['percent']}%',
      ),
      owners: (json['owners'] as List<dynamic>).mapL(
        (owner) => FactoryOwner.fromJson(owner as Map<String, dynamic>),
      ),
      bootedSimulators: (json['simulators'] as List<dynamic>).mapL(
        (simulator) => (simulator as Map<String, dynamic>)['name'] as String,
      ),
    );
  }
}
