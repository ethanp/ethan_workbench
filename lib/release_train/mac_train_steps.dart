import 'dart:io';

import 'package:path/path.dart' as path;

import '../feedback_service/feedback_service_client.dart';
import 'flaky_tests.dart';

/// How the release train reaches Workbench's deploy queue and the feedback
/// service from this Mac.
class const MacTrainSteps(
  /// `Active/`.
  final String codeRoot,
) {
  static const _queueTakesAtMost = Duration(minutes: 5);

  /// Puts one app in Workbench's deploy queue, where an earlier waiting one
  /// covers it, and resolves to that job's id.
  Future<String?> deploy(String appId, String platform) async {
    final ProcessResult queued = await Process.run(
      path.join(codeRoot, 'Flutter/workbench/scripts/workbench'),
      ['deploy', appId, if (platform == 'macos') '--macos'],
      workingDirectory: codeRoot,
    ).timeout(_queueTakesAtMost);
    // An already queued app is no failure: the command prints the job that has
    // it.
    if (queued.exitCode != 0) {
      final String errors = '${queued.stderr}'.trim();
      throw ProcessException(
        'workbench',
        ['deploy', appId],
        errors.isEmpty ? '${queued.stdout}'.trim() : errors,
        queued.exitCode,
      );
    }
    // Dart may print "Running build hooks..." ahead of the job's line, unbroken.
    return RegExp(
      r'([^\s.]+)\t[^\t\n]+\t(?:ios|macos)\t\w+$',
      multiLine: true,
    ).firstMatch('${queued.stdout}')?.group(1);
  }

  /// Adds [tests] to the flaky tests item no session has started, or files one.
  static Future<void> fileFlakyTests(
    FeedbackServiceClient feedbackService,
    List<FlakyTest> tests,
  ) => feedbackService.post('/flaky-tests', {
    'itemOpening': FlakyTests.itemOpening,
    'sentAt': DateTime.now().toUtc().toIso8601String(),
    'tests': [for (final test in tests) test.toJson()],
  });
}
