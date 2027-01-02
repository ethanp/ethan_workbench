import 'dart:io';

import 'package:path/path.dart' as path;

/// Why the factory starts nothing new, and the limits it keeps to but for the
/// session bays, which `SessionBays` owns. Read by
/// everything that starts work: the feedback sessions, timed test runs and the
/// deploy queue.
class const FactoryHold(
  /// Where the pause and the test slots are kept, for every checkout.
  final String folder,
) {
  factory onThisMac() => FactoryHold(
    path.join(Platform.environment['HOME']!, '.workbench-factory'),
  );

  static const testRunsAtOnce = 2;
  static const leastFreeDiskGB = 20;

  File get pauseFile => File(path.join(folder, 'paused'));

  bool get isPaused => pauseFile.existsSync();

  /// The size of the volume holding the home folder, and what is free on it.
  static Future<({double totalGB, double freeGB})> dataVolume() async {
    final ProcessResult volume = await Process.run('/bin/df', [
      '-k',
      Platform.environment['HOME']!,
    ]);
    final String row = (volume.stdout as String).trim().split('\n').last;
    final List<String> columns = row.split(RegExp(r'\s+'));
    return (
      totalGB: int.parse(columns[1]) / (1024 * 1024),
      freeGB: int.parse(columns[3]) / (1024 * 1024),
    );
  }

  static Future<double> freeDiskGB() async => (await dataVolume()).freeGB;

  /// Why no new work may start, or null.
  Future<String?> reason({double? freeGB}) async {
    if (isPaused) {
      return 'The factory is paused. Resume it with scripts/factory resume.';
    }
    final double free = freeGB ?? await freeDiskGB();
    if (free >= leastFreeDiskGB) return null;
    return 'Only ${free.floor()} GB of disk is free; new work waits for '
        '$leastFreeDiskGB GB.';
  }
}
