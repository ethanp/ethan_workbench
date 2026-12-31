import 'dart:io';

import '../factory/factory_hold.dart';

/// The one-minute load average of this Mac, or 0 where it cannot be read.
double oneMinuteLoad() {
  final ProcessResult sysctl = Process.runSync('/usr/sbin/sysctl', [
    '-n',
    'vm.loadavg',
  ]);
  // `{ 2.31 2.10 1.98 }`
  final List<String> fields = '${sysctl.stdout}'.trim().split(RegExp(r'\s+'));
  return fields.length > 1 ? double.tryParse(fields[1]) ?? 0 : 0;
}

/// How busy this Mac is at one moment, and what that allows of test runs.
class const MacLoad({
  required final double oneMinute,
  required final int cores,

  /// macOS's memory pressure level: 1 normal, 2 warning, 4 critical.
  required final int memoryPressure,
}) {
  /// Above this many times its cores the Mac is far over them.
  static const _farOverCores = 3;

  static MacLoad now() {
    final ProcessResult pressure = Process.runSync('/usr/sbin/sysctl', [
      '-n',
      'kern.memorystatus_vm_pressure_level',
    ]);
    return MacLoad(
      oneMinute: oneMinuteLoad(),
      cores: Platform.numberOfProcessors,
      memoryPressure: int.tryParse('${pressure.stdout}'.trim()) ?? 1,
    );
  }

  /// [now], unless `TEST_MAC_LOAD` of [environment] stands in for it, as
  /// `load,memory pressure` on 8 cores.
  static MacLoad nowOrSetBy(Map<String, String> environment) {
    final String? standIn = environment['TEST_MAC_LOAD'];
    if (standIn == null) return now();
    final List<String> fields = standIn.split(',');
    return MacLoad(
      oneMinute: double.parse(fields[0]),
      cores: 8,
      memoryPressure: int.parse(fields[1]),
    );
  }

  bool get isMemoryShort => memoryPressure > 1;

  /// A test that fails now may have failed for want of memory or CPU.
  bool get isOverloaded => isMemoryShort || oneMinute > _farOverCores * cores;

  /// Packages the release train checks side by side, which its time estimates
  /// count as its lanes.
  int get packagesAtOnce => isMemoryShort ? 1 : 2;

  int get testRunsAtOnce => isMemoryShort ? 1 : FactoryHold.testRunsAtOnce;

  /// Test files one `flutter test` runs side by side, or null for its own
  /// default of half the cores.
  int? get testFilesAtOnce => isMemoryShort ? 2 : null;
}
