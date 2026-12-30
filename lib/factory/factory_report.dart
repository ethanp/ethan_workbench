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

/// What `factory status --json` reports.
class const FactoryReport({
  required final bool isPaused,
  required final String? holdReason,
  required final List<String> warnings,
  required final double load,
  required final int freeDiskGB,
  required final int? gpuPercent,

  /// `WindowServer 12%`, heaviest first.
  required final List<String> gpuApps,
  required final List<FactoryOwner> owners,
  required final List<String> bootedSimulators,
}) {
  factory fromJson(Map<String, dynamic> json) {
    final gpu = json['gpu'] as Map<String, dynamic>;
    return FactoryReport(
      isPaused: json['isPaused'] as bool,
      holdReason: json['holdReason'] as String?,
      warnings: (json['warnings'] as List<dynamic>).cast<String>(),
      load: (json['load'] as num).toDouble(),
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
