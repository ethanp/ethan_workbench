import 'dart:async';
import 'dart:io';

import 'flutter_test_report.dart';

/// Ends a test run in which one test has stopped finishing. A widget test that
/// awaits real work (a picture, a file) on its fake clock never returns, and
/// Flutter gives it ten minutes before saying so, without saying why.
class StuckTestWatch({
  required final File report,
  required final Duration stuckAfter,

  /// Called once, with the id of the stuck test.
  required final Future<void> Function(int testId) endTestRun,
  required final void Function(String line) log,
  final Duration checkEvery = const Duration(seconds: 2),
}) {
  final Map<int, DateTime> _firstSeen = {};
  Timer? _timer;

  void start() => _timer = Timer.periodic(checkEvery, (_) => _check());

  void stop() => _timer?.cancel();

  void _check() {
    if (!report.existsSync()) return;
    final Map<int, UnfinishedTest> unfinished = FlutterTestReport(
      report.readAsStringSync(),
      packageFolder: Directory.current.path,
    ).unfinishedTests;
    final now = DateTime.now();
    for (final MapEntry(key: id, value: test) in unfinished.entries) {
      if (now.difference(_firstSeen[id] ??= now) < stuckAfter) continue;
      stop();
      log(
        'STUCK: "${test.name}" in ${test.file} had not finished after '
        '${stuckAfter.inSeconds}s, so the run was stopped.',
      );
      log(
        'A testWidgets body runs on a fake clock: awaiting a picture, a file, '
        'a socket or a process',
      );
      log(
        'there never returns. Do that inside tester.runAsync, and draw screens '
        'with',
      );
      log(
        'ERenderedScreen or tester.loadImages() from '
        'package:ethan_ui/testing.dart.',
      );
      endTestRun(id);
      return;
    }
  }
}
