import 'change_forecast.dart';
import 'factory_hold.dart';
import 'release_train.dart';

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

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'stoppable': isStoppable,
    'processCount': processCount,
    'cpuPercent': cpuPercent,
    'memoryMB': memoryMB,
  };
}

/// A session's test run through the timing script, which either holds one of
/// the test slots or waits for one.
class const TestRun({
  /// The first 8 characters of each of its items' ids; empty for a session you
  /// started.
  required final List<String> feedbackIds,
  required final bool isWaiting,
}) {
  Map<String, dynamic> toJson() => {
    'feedbackIds': feedbackIds,
    'isWaiting': isWaiting,
  };

  factory fromJson(Map<String, dynamic> json) => TestRun(
    feedbackIds: (json['feedbackIds'] as List<dynamic>).cast<String>(),
    isWaiting: json['isWaiting'] as bool,
  );

  /// Equal for two readings that say the same.
  String get signature => '${feedbackIds.join(',')} $isWaiting';
}

/// What a [FactoryReport.utilizationPercent] means for the work. Over 200 is
/// also where a test run's time stops counting.
enum UtilizationZone({required final int abovePercent}) {
  spare(abovePercent: 0),
  target(abovePercent: 100),
  overloaded(abovePercent: 200),
}

/// The processor's load [at] one moment.
class const LoadReading({
  required final DateTime at,

  /// Processes running or waiting for a core, averaged over the past minute.
  required final double load,
}) {
  factory fromJson(Map<String, dynamic> json) => LoadReading(
    at: DateTime.fromMillisecondsSinceEpoch(json['at'] as int),
    load: (json['load'] as num).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'at': at.millisecondsSinceEpoch,
    'load': load,
  };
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
  final ReleaseTrain releaseTrain = const ReleaseTrain(),
  final List<TestRun> testRuns = const [],
  final List<ChangeForecast> changeForecasts = const [],

  /// The past 3 hours, oldest first, ending with [load]. Sparse while the Mac
  /// slept or nothing was recording.
  final List<LoadReading> loadHistory = const [],
  final int feedbackSessionLimit = FactoryHold.workingFeedbackSessionLimit,
  final int testSlotCount = FactoryHold.testRunsAtOnce,
}) {
  /// This report with the release train as read since.
  FactoryReport withReleaseTrain(ReleaseTrain releaseTrain) => FactoryReport(
    isPaused: isPaused,
    holdReason: holdReason,
    warnings: warnings,
    load: load,
    coreCount: coreCount,
    freeDiskGB: freeDiskGB,
    gpuPercent: gpuPercent,
    gpuApps: gpuApps,
    owners: owners,
    bootedSimulators: bootedSimulators,
    releaseTrain: releaseTrain,
    testRuns: testRuns,
    changeForecasts: changeForecasts,
    loadHistory: loadHistory,
    feedbackSessionLimit: feedbackSessionLimit,
    testSlotCount: testSlotCount,
  );

  /// The processor's load as a percentage of its cores: 100 is every core busy
  /// with nothing waiting.
  int get utilizationPercent => (load * 100 / coreCount).round();

  int get takenTestSlotCount =>
      testRuns.where((testRun) => !testRun.isWaiting).length;

  UtilizationZone get utilizationZone => UtilizationZone.values.lastWhere(
    (zone) => load * 100 / coreCount > zone.abovePercent,
    orElse: () => UtilizationZone.spare,
  );

  factory fromJson(Map<String, dynamic> json) {
    final gpu = json['gpu'] as Map<String, dynamic>;
    final limits = json['limits'] as Map<String, dynamic>;
    return FactoryReport(
      isPaused: json['isPaused'] as bool,
      holdReason: json['holdReason'] as String?,
      warnings: (json['warnings'] as List<dynamic>).cast<String>(),
      load: (json['load'] as num).toDouble(),
      coreCount: json['coreCount'] as int,
      releaseTrain: ReleaseTrain.fromJson(
        json['releaseTrain'] as Map<String, dynamic>,
      ),
      changeForecasts: (json['changeForecasts'] as List<dynamic>? ?? const [])
          .map(
            (forecast) =>
                ChangeForecast.fromJson(forecast as Map<String, dynamic>),
          )
          .toList(),
      testRuns: (json['testRuns'] as List<dynamic>)
          .map((testRun) => TestRun.fromJson(testRun as Map<String, dynamic>))
          .toList(),
      loadHistory: (json['loadHistory'] as List<dynamic>)
          .map(
            (reading) => LoadReading.fromJson(reading as Map<String, dynamic>),
          )
          .toList(),
      feedbackSessionLimit: limits['workingFeedbackSessions'] as int,
      testSlotCount: limits['testRunsAtOnce'] as int,
      freeDiskGB: json['freeDiskGB'] as int,
      gpuPercent: gpu['devicePercent'] as int?,
      gpuApps: (gpu['apps'] as List<dynamic>)
          .map(
            (app) =>
                '${(app as Map<String, dynamic>)['name']} ${app['percent']}%',
          )
          .toList(),
      owners: (json['owners'] as List<dynamic>)
          .map((owner) => FactoryOwner.fromJson(owner as Map<String, dynamic>))
          .toList(),
      bootedSimulators: (json['simulators'] as List<dynamic>)
          .map(
            (simulator) =>
                (simulator as Map<String, dynamic>)['name'] as String,
          )
          .toList(),
    );
  }
}
