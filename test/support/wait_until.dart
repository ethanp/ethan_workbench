import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Catches a hang, and is never what a passing test waits for: a busy Mac can
/// take many times longer than an idle one.
const _longestWait = Duration(seconds: 20);

/// Waits for work in the background to have happened, which [holds] tells.
/// Fails with [what] when it never does. In a widget test, use
/// [PumpUntil.pumpUntil].
Future<void> until(
  FutureOr<bool> Function() holds, {
  required String what,
}) async {
  final waited = Stopwatch()..start();
  while (!await holds()) {
    if (waited.elapsed > _longestWait) fail('Never: $what');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

extension PumpUntil on WidgetTester {
  /// Draws frames, with real time between them for work that reads files,
  /// decodes pictures or calls a server, until [holds]. Each frame moves the
  /// test's own clock on by 50 ms.
  Future<void> pumpUntil(bool Function() holds, {required String what}) async {
    final waited = Stopwatch()..start();
    while (!holds()) {
      if (waited.elapsed > _longestWait) fail('Never: $what');
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await pump(const Duration(milliseconds: 50));
    }
  }
}
