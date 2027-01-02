import 'dart:io';
import 'dart:math';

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
    return jobIdIn('${queued.stdout}');
  }

  /// The job `workbench deploy` says it queued, or null when [output] has none.
  /// Dart may print "Running build hooks..." ahead of the job's line, unbroken.
  static String? jobIdIn(String output) => RegExp(
    r'([^\s.]+)\t[^\t\n]+\t(?:ios|macos)\t\w+$',
    multiLine: true,
  ).firstMatch(output)?.group(1);

  /// Adds [tests] to the flaky tests item no session has started, or files one.
  static Future<void> fileFlakyTests(
    FeedbackServiceClient feedbackService,
    List<FlakyTest> tests,
  ) => feedbackService.post('/flaky-tests', {
    'itemOpening': FlakyTests.itemOpening,
    'sentAt': DateTime.now().toUtc().toIso8601String(),
    'tests': [for (final test in tests) test.toJson()],
  });

  /// Files feedback that a whole suite fails, with a session of its own, unless
  /// one so [heading]ed is open. [message] opens with [heading] on its own line.
  static Future<void> fileFailedSuite(
    FeedbackServiceClient feedbackService, {
    required String heading,
    required String app,
    required String message,
  }) async {
    final open =
        (await feedbackService.get('/feedback?status=open'))['feedback']
            as List<dynamic>;
    final bool isOpen = open.any(
      (item) => ((item as Map<String, dynamic>)['message'] as String)
          .startsWith('$heading\n'),
    );
    if (isOpen) return;
    await feedbackService.put('/feedback/${_randomId()}', {
      'app': app,
      'message': message,
      'sentAt': DateTime.now().toUtc().toIso8601String(),
      'platform': 'release train',
      'ownSession': true,
    });
  }

  /// A random UUID, as the service takes for an id.
  static String _randomId() {
    final random = Random.secure();
    String hex(int length) => [
      for (var digit = 0; digit < length; digit++)
        random.nextInt(16).toRadixString(16),
    ].join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + random.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}';
  }
}
