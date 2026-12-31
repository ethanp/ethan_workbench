import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import '../agents/agent_change_log.dart';
import '../feedback_service/feedback_service_client.dart';
import '../hand_over/hand_over.dart';
import '../release_train/feedback_copies.dart';
import '../release_train/git_checkout.dart';
import 'workbench_daemon_client.dart';
import 'workbench_package.dart';

/// `workbench hand-over`: sends finished, uncommitted changes on main to the
/// release train.
class const HandOverCommands({
  required final WorkbenchPackage workbenchPackage,
  required final void Function(String line) writeLine,

  /// `FEEDBACK_URLS` and `FEEDBACK_PASSWORD`, which `scripts/workbench` sets,
  /// and what Claude Code gives a session's commands.
  required final Map<String, String> environment,
  required final http.Client httpClient,
}) {
  static const usage =
      'Usage: workbench hand-over "<what changed, at most 90 characters>" '
      '<changed file>... [--app <project id>]...';

  Future<void> run(List<String> arguments) async {
    final List<String> positional = [];
    final List<String> apps = [];
    for (var index = 0; index < arguments.length; index++) {
      if (arguments[index] != '--app') {
        positional.add(arguments[index]);
        continue;
      }
      if (++index == arguments.length) throw const CommandFailure(usage);
      apps.add(arguments[index]);
    }
    if (positional.length < 2) throw const CommandFailure(usage);
    final String codeRoot = workbenchPackage.root.parent.parent.path;
    // The script changes folder, so it says where it was called from.
    final String calledFrom = environment['WORKBENCH_CALLED_FROM'] ?? codeRoot;
    final String? sessionId = environment['CLAUDE_CODE_SESSION_ID'];
    try {
      await HandOver(
        FeedbackCopies(codeRoot),
        feedbackService: FeedbackServiceClient.fromEnvironment(
          environment,
          httpClient,
        ),
        changeLog: AgentChangeLog(
          folder: path.join(environment['HOME']!, '.claude', 'agent-work'),
        ),
        writeLine: writeLine,
      ).handOver(
        [
          for (final file in positional.skip(1))
            path.normalize(path.join(calledFrom, file)),
        ],
        summary: positional.first,
        sessionId: sessionId == null || sessionId.isEmpty ? null : sessionId,
        apps: apps,
      );
    } on CannotHandOver catch (failure) {
      throw CommandFailure(failure.message);
    } on CannotLand catch (failure) {
      throw CommandFailure(failure.message);
    } on FeedbackServiceFailure catch (failure) {
      throw CommandFailure('Nothing was handed over: ${failure.message}');
    } on GitFailure catch (failure) {
      throw CommandFailure('$failure');
    }
  }
}
