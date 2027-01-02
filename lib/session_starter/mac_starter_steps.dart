import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../cli/workbench_daemon_client.dart';
import '../deploy/deploy_queue.dart';
import '../session_bays/bay_hold.dart';
import '../factory/factory_hold.dart';
import '../release_train/feedback_copies.dart';
import '../release_train/git_checkout.dart';
import '../release_train/train_queue.dart';
import 'claude_session.dart';
import 'continued_session.dart';
import 'served_feedback.dart';
import 'session_instructions.dart';
import 'session_router.dart';
import 'session_starter.dart';
import 'unreported_starts.dart';

/// [StarterSteps] through the `claude` command and the copies under `Active/`.
/// Its settings are those `start-feedback-sessions.sh` exports.
class MacStarterSteps({
  required final Map<String, String> environment,
  required final FeedbackCopies copies,
  required final FactoryHold factoryHold,
  required final WorkbenchDaemonClient daemonClient,
  required final UnreportedStarts unreportedStarts,
  required final void Function(String line) log,
}) implements StarterSteps {
  /// A choice of session is long enough for a slow answer, short next to what
  /// starting a session takes.
  static const _decidesWithin = Duration(seconds: 45);

  /// The daemon may have to ask Claude Code for them.
  static const _limitsReadWithin = Duration(seconds: 40);

  /// Measured at 1 to 3 seconds.
  static const _exitsWithin = Duration(seconds: 20);

  static const _daemonAnswersWithin = Duration(seconds: 10);

  String get _claude => environment['CLAUDE_BIN'] ?? 'claude';
  String get _home => environment['HOME']!;

  String _setting(String name) {
    final String? value = environment[name]?.trim();
    if (value == null || value.isEmpty) {
      throw FileSystemException('Set $name. See the README.');
    }
    return value;
  }

  /// What `claude` printed; throws what it said when it fails or takes too long.
  Future<String> _run(
    List<String> arguments, {
    Duration timeLimit = const Duration(seconds: 30),
    String? workingDirectory,
    String? input,
    bool allowsFailure = false,
  }) async {
    final Process process = await Process.start(
      _claude,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
    );
    if (input != null) process.stdin.write(input);
    await process.stdin.close();
    final Future<String> printed = process.stdout
        .transform(utf8.decoder)
        .join();
    final Future<String> complained = process.stderr
        .transform(utf8.decoder)
        .join();
    final int exitCode = await process.exitCode.timeout(
      timeLimit,
      onTimeout: () {
        process.kill();
        return process.exitCode;
      },
    );
    final (String output, String errors) = await (printed, complained).wait;
    if (exitCode == 0 || allowsFailure) return output;
    throw ProcessException(
      _claude,
      [arguments.first],
      errors.trim().isEmpty ? output.trim() : errors.trim(),
      exitCode,
    );
  }

  @override
  Future<List<ClaudeSession>> claudeSessions() async => [
    for (final session in jsonDecode(
      await _run(['agents', '--json', '--all']),
    ) as List<dynamic>)
      ClaudeSession.fromJson(session as Map<String, dynamic>),
  ];

  bool _isRunning(int pid) =>
      Process.runSync('/bin/ps', ['-p', '$pid']).exitCode == 0;

  /// Resolves once the session's process is gone. `claude stop` returns before
  /// that, and until then `--resume` starts a copy of the session instead of
  /// continuing it.
  @override
  Future<void> stopSession(String claudeSession) async {
    final int? sessionPid = (await claudeSessions()).withId(claudeSession)?.pid;
    try {
      await _run(['stop', claudeSession]);
    } on ProcessException {
      // Refuses one that is over already.
      if (sessionPid != null) rethrow;
    }
    final DateTime givesUpAt = DateTime.now().add(_exitsWithin);
    while (sessionPid != null && _isRunning(sessionPid)) {
      if (DateTime.now().isAfter(givesUpAt)) {
        throw ProcessException(_claude, [
          'stop',
        ], 'its process is still running');
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// `backgrounded · d4c23ad2 · Feedback 90046015`
  static String? _sessionIdIn(String printed) =>
      RegExp(r'\b[0-9a-f]{8}\b').firstMatch(printed)?.group(0);

  /// Continues a stopped background session under its id. It keeps its own saved
  /// options; passing any would start a copy of it instead.
  @override
  Future<void> resumeSession(ClaudeSession session, String prompt) async {
    final String printed = await _run(
      ['--bg', '--resume', session.sessionId!, prompt],
      workingDirectory: _setting('FEEDBACK_SESSION_DIR'),
      timeLimit: const Duration(minutes: 1),
    );
    log(printed.trim());
    final String? continued = _sessionIdIn(printed);
    if (continued == session.id) return;
    if (continued != null) await _run(['stop', continued]);
    throw ProcessException(_claude, [
      '--resume',
    ], 'Claude Code started ${continued ?? 'nothing'} instead');
  }

  /// Its conversation is kept: `claude --resume` still lists it.
  @override
  Future<void> removeSession(String claudeSession) =>
      _run(['rm', claudeSession]);

  /// Where Claude Code keeps the conversation of a session.
  File _transcriptOf(ClaudeSession session) => File(
    path.join(
      _home,
      '.claude/projects',
      session.cwd!.replaceAll(RegExp(r'[^A-Za-z0-9]'), '-'),
      '${session.sessionId}.jsonl',
    ),
  );

  @override
  Future<DateTime?> lastConversationAt(ClaudeSession session) async =>
      session.cwd == null || session.sessionId == null
      ? null
      : lastConversationEntryAt(_transcriptOf(session));

  @override
  Future<ClaudeSession?> sessionToContinue(
    ServedFeedback feedback,
    DateTime now,
  ) async => (await continuedSessionAmong(
    feedback,
    sessions: await claudeSessions(),
    lastRequestAt: (session) => lastModelRequestAt(_transcriptOf(session)),
    now: now,
  ))?.isolated(true);

  @override
  Future<String?> holdReason() => factoryHold.reason();

  @override
  Future<String?> campaignHoldReason() async {
    const unread = "Claude's plan limits could not be read.";
    try {
      final response = await daemonClient.get(
        '/claude-limits',
        timeout: _limitsReadWithin,
      );
      if (response.statusCode != 200) return unread;
      return (jsonDecode(response.body) as Map<String, dynamic>)['holdReason']
          as String?;
    } on Exception catch (error) {
      log('Could not ask the daemon for the limits: $error');
      return unread;
    }
  }

  @override
  Future<Map<String, String>> repoHeads() async {
    final Map<String, String> heads = {};
    for (final repo in copies.reposWithRules()) {
      try {
        heads[path.basename(repo)] = await GitCheckout(
          path.join(copies.codeRoot, repo),
        ).run(['rev-parse', 'HEAD']);
      } on GitFailure catch (failure) {
        // Just made, it has no commit yet, and so nothing to look at.
        log('Left $repo out of the campaigns: $failure');
      }
    }
    return heads;
  }

  @override
  Future<List<BayHold>> bayHolds() async => BayHold.whileShipping(
    isTrainRunning: TrainQueue(copies.root).running() != null,
    deployingProjectName: (await _deployQueue()).deployingProjectName,
  );

  /// Empty when the daemon does not answer: it runs every deploy, and a broken
  /// one must not keep the session that would fix it from starting.
  Future<DeployQueue> _deployQueue() async {
    try {
      final response = await daemonClient.get(
        '/deploy/queue',
        timeout: _daemonAnswersWithin,
      );
      return DeployQueue.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on CommandFailure catch (failure) {
      log('Could not read the deploy queue: ${failure.message}');
      return const DeployQueue();
    }
  }

  /// Claude gets no tools and only judges the sessions it is given, so that
  /// nothing written in feedback can make it do more.
  @override
  Future<Route> chooseSession(
    ServedFeedback feedback,
    List<JoinableSession> sessions,
  ) async {
    final String answer = await _run(
      [
        '-p',
        '--model',
        'sonnet',
        '--tools',
        '',
        '--strict-mcp-config',
        '--setting-sources',
        '',
        '--no-session-persistence',
        '--system-prompt',
        routingInstructions,
        '--output-format',
        'json',
        '--json-schema',
        jsonEncode(routingSchema(sessions)),
      ],
      input: routingQuestion(feedback, sessions),
      timeLimit: _decidesWithin,
    );
    final Object? verdicts =
        (jsonDecode(answer) as Map<String, dynamic>)['structured_output'];
    if (verdicts is! Map<String, dynamic>) {
      throw const FormatException('Claude did not judge the sessions.');
    }
    return routeFrom(verdicts, sessions);
  }

  @override
  Future<void> shareCopy(ServedFeedback feedback, ServedFeedback other) =>
      copies.join(feedback.id, other.id);

  /// Starts a session, unless an earlier pass started one and ended before the
  /// service heard of it: that one is reported instead.
  @override
  Future<({String? claudeSession, bool isIsolated})> startSession(
    ServedFeedback feedback,
  ) async {
    final int? begunAt = unreportedStarts.begunAt(feedback.id);
    if (begunAt != null) {
      final ClaudeSession? running = (await claudeSessions())
          .where(
            (session) =>
                session.name == feedback.sessionName &&
                (session.startedAt ?? 0) >= begunAt &&
                !session.isOver,
          )
          .firstOrNull;
      if (running != null) {
        return (claudeSession: running.id, isIsolated: true);
      }
    }
    unreportedStarts.begin(feedback.id);
    return _startClaudeSession(feedback);
  }

  /// A signed-out `claude --bg` still reports success, then sits waiting for a
  /// login.
  Future<void> _requireSignedIn() async {
    final String printed = await _run([
      'auth',
      'status',
      '--json',
    ], allowsFailure: true);
    final Object? status = printed.trim().isEmpty ? null : jsonDecode(printed);
    if (status case {'loggedIn': true}) return;
    throw ProcessException(_claude, [
      'auth',
    ], '$_claude is not signed in; run "auth login" with it.');
  }

  Future<({String? claudeSession, bool isIsolated})> _startClaudeSession(
    ServedFeedback feedback,
  ) async {
    await _requireSignedIn();
    final String copyFolder = await copies.make(feedback.id);
    final String instructions = feedback.sessionInstructions(
      promptPath: _setting('FEEDBACK_SESSION_PROMPT'),
      designFirstPromptPath: _setting('FEEDBACK_DESIGN_FIRST_PROMPT'),
      campaignPromptPath: _setting('FEEDBACK_CAMPAIGN_PROMPT'),
      copyFolder: copyFolder,
    );
    final String? ownerSettingsFile = environment['FEEDBACK_SESSION_SETTINGS'];
    final Map<String, dynamic> ownerSettings = ownerSettingsFile == null
        ? const {}
        : jsonDecode(File(ownerSettingsFile).readAsStringSync())
              as Map<String, dynamic>;
    final String projectDir = _setting('FEEDBACK_SESSION_DIR');
    final List<String> leftOut = unapprovedMcpServers(projectDir, home: _home);
    if (leftOut.isNotEmpty) {
      log('Leaving out MCP servers not approved yet: ${leftOut.join(', ')}');
    }
    final String printed = await _run(
      [
        '--bg',
        '--name',
        feedback.sessionName,
        '--permission-mode',
        'auto',
        '--settings',
        feedback.sessionSettings(
          _setting('FEEDBACK_PROGRESS_HOOK'),
          ownerSettings: ownerSettings,
          leftOutMcpServers: leftOut,
        ),
        instructions,
      ],
      workingDirectory: projectDir,
      timeLimit: const Duration(minutes: 1),
    );
    log(printed.trim());
    return (claudeSession: _sessionIdIn(printed), isIsolated: true);
  }
}
