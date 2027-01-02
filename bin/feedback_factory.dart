// The programs of the factory that run outside the Workbench daemon: the session
// starter, the feedback sessions' copies of the code, the release train, timed
// test runs, `scripts/factory`, and what Claude Code runs for a session: the
// feedback MCP server and the hooks. `feedback_service/mac/feedback-factory.sh` compiles and runs
// it, with FEEDBACK_CODE_ROOT set to `Active/` and FEEDBACK_WORKBENCH to the
// package the script is of.
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:workbench/checks/test_run_log.dart';
import 'package:workbench/checks/test_run_processes.dart';
import 'package:workbench/checks/test_time_report.dart';
import 'package:workbench/checks/timed_test.dart';
import 'package:workbench/cli/workbench_daemon_client.dart';
import 'package:workbench/cli/workbench_package.dart';
import 'package:workbench/factory/build_sweep.dart';
import 'package:workbench/factory/factory_control.dart';
import 'package:workbench/factory/factory_hold.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/feedback_mcp/feedback_mcp_server.dart';
import 'package:workbench/feedback_mcp/saved_pictures.dart';
import 'package:workbench/feedback_service/feedback_service_client.dart';
import 'package:workbench/finishing/shipped_change.dart';
import 'package:workbench/release_train/check_runner.dart';
import 'package:workbench/release_train/feedback_copies.dart';
import 'package:workbench/release_train/mac_train_steps.dart';
import 'package:workbench/release_train/release_train_runner.dart';
import 'package:workbench/session_hooks/change_record_hook.dart';
import 'package:workbench/session_hooks/hook_reply.dart';
import 'package:workbench/session_hooks/progress_hook.dart';
import 'package:workbench/session_hooks/question_hook.dart';
import 'package:workbench/session_hooks/said_summarizer.dart';
import 'package:workbench/session_hooks/test_runner_hook.dart';
import 'package:workbench/session_starter/mac_starter_steps.dart';
import 'package:workbench/session_starter/session_pass.dart';
import 'package:workbench/session_starter/session_starter.dart';
import 'package:workbench/session_starter/unreported_starts.dart';
import 'package:workbench/tooling/this_process.dart';

const _usage = '''Usage: feedback_factory <command>
  start-sessions               one pass of the session starter
  await-arrival [count]        returns once something arrives, or after a minute
  ship <id> [<app>...]         queues what the copy committed and waits for a train
  run-owed-full-suites         runs whole what landings tested only part of,
                               when the Mac is idle
  make <id> | join <id> <other id> | check <id> | check-committed <id>
  changes <id> <since> [<earlier commits, as JSON>]
  changes-so-far <id> <since> [<earlier commits, as JSON>]
  unlanded <id> | landing <id> <since>
  factory status [--json] [--disk] | pause | stop [--all | <owner id>] | resume
  build-sweep [--dry-run]      removes build output unused for days, and the
                               temp files of test runs that died and the saved
                               pictures of resolved feedback
  timed-test [<flutter test arguments> | <node test files>]
  test-times [--hours <count>] what testing cost each session
  feedback-mcp                 the feedback MCP server, over stdio
  question-hook                Claude Code hooks, each given its event on stdin:
  progress-hook <id> | record-change-hook | test-runner-hook
  summarize-said <said> <said at> <id>...
                               writes the diary's line for what was said''';

class _Factory(final String codeRoot, final http.Client httpClient) {
  late final FeedbackCopies copies = FeedbackCopies(codeRoot);
  late final String workbenchRoot = Platform.environment['FEEDBACK_WORKBENCH']!;
  late final FactoryHold factoryHold = FactoryHold.onThisMac();
  late final FactoryControl factoryControl = FactoryControl(
    workbenchRoot,
    factoryHold,
  );
  late final FeedbackServiceClient feedbackService =
      FeedbackServiceClient.fromEnvironment(Platform.environment, httpClient);

  late final CheckRunner checkRunner = CheckRunner(codeRoot);
  late final ReleaseTrainRunner releaseTrain = ReleaseTrainRunner(
    copies,
    runCheck: checkRunner.run,
    resolveDependencies: checkRunner.resolveDependencies,
    formatDartFiles: checkRunner.formatDartFiles,
    deploy: MacTrainSteps(codeRoot).deploy,
    fileFlakyTests: (tests) =>
        MacTrainSteps.fileFlakyTests(feedbackService, tests),
    fileFailedSuite: ({required heading, required app, required message}) =>
        MacTrainSteps.fileFailedSuite(
          feedbackService,
          heading: heading,
          app: app,
          message: message,
        ),
    holdReason: factoryHold.reason,
    urgentFeedbackIds: () async {
      try {
        return {
          for (final item
              in (await feedbackService.get(
                    '/feedback?status=open',
                  ))['feedback']
                  as List<dynamic>)
            if ((item as Map<String, dynamic>)['urgent'] == true)
              item['id'] as String,
        };
      } on FeedbackServiceFailure catch (failure) {
        // The train still runs; only the urgent order is lost.
        stdout.writeln('Could not ask what is urgent: ${failure.message}');
        return const {};
      }
    },
  );

  late final UnreportedStarts unreportedStarts = UnreportedStarts(
    path.join(
      Platform.environment['HOME']!,
      '.feedback-unreported-starts.json',
    ),
  );
  late final MacStarterSteps starterSteps = MacStarterSteps(
    environment: Platform.environment,
    copies: copies,
    factoryHold: factoryHold,
    daemonClient: WorkbenchDaemonClient(
      workbenchPackage: WorkbenchPackage(Directory(workbenchRoot)),
      httpClient: httpClient,
    ),
    unreportedStarts: unreportedStarts,
    log: stdout.writeln,
  );

  Future<void> runOwedFullSuites() async {
    final sessions = await starterSteps.claudeSessions();
    if (sessions.any((session) => session.isWorkingOnFeedback)) return;
    await releaseTrain.runOwedFullSuites();
  }

  Future<void> startSessions() {
    final String home = Platform.environment['HOME']!;
    return SessionPass(
      starter: SessionStarter(
        feedbackService: feedbackService,
        steps: starterSteps,
        log: stdout.writeln,
      ),
      unreportedStarts: unreportedStarts,
      copies: copies,
      lockFile: path.join(home, '.feedback-start-sessions.lock'),
    ).run();
  }

  List<CommitRange> _commitRanges(List<String> arguments) => [
    if (arguments.length > 2)
      for (final range in jsonDecode(arguments[2]) as List<dynamic>)
        CommitRange.fromJson(range as Map<String, dynamic>),
  ];

  String _described(Map<String, dynamic> status) {
    final gpu = status['gpu'] as Map<String, dynamic>;
    final owners = [
      for (final owner in status['owners'] as List<dynamic>)
        FactoryOwner.fromJson(owner as Map<String, dynamic>),
    ];
    return [
      'Load ${status['load']} · GPU ${gpu['devicePercent']}% · '
          '${status['freeDiskGB']} GB free',
      ?status['holdReason'] as String?,
      '',
      for (final owner in owners)
        '${'${owner.cpuPercent}'.padLeft(4)}% '
            '${'${owner.memoryMB}'.padLeft(6)} MB '
            '${'${owner.processCount}'.padLeft(3)}  ${owner.name}  '
            '[${owner.id}]',
      for (final simulator in status['simulators'] as List<dynamic>)
        'Booted simulator: ${(simulator as Map<String, dynamic>)['name']}',
      for (final group in status['disk'] as List<dynamic>? ?? const [])
        '${'${(group as Map<String, dynamic>)['gigabytes']}'.padLeft(6)} GB  '
            '${group['name']}'
            '${group['isRegenerable'] == true ? ' (regenerable)' : ''}',
    ].join('\n');
  }

  Future<void> _runFactory(List<String> arguments) async {
    switch (arguments) {
      case ['status', ...final options]:
        final Map<String, dynamic> status = await factoryControl.status(
          withDisk: options.contains('--disk'),
        );
        stdout.writeln(
          options.contains('--json') ? jsonEncode(status) : _described(status),
        );
      case ['pause']:
        await factoryControl.pause();
        stdout.writeln('Paused. Work under way finishes; nothing new starts.');
      case ['stop'] || ['stop', _]:
        final survivors = await factoryControl.stop(
          arguments.elementAtOrNull(1),
        );
        if (survivors.isEmpty) {
          stdout.writeln('Stopped.');
        } else {
          stdout.writeln(
            'Still running: '
            '${survivors.map((owner) => '${owner.name} (${owner.processCount})').join(', ')}',
          );
          exitCode = 1;
        }
      case ['resume']:
        await factoryControl.resume(log: stdout.writeln);
        stdout.writeln('Resumed.');
      default:
        stderr.writeln(_usage);
        exitCode = 64;
    }
  }

  Future<void> _removePicturesOfResolvedFeedback() async {
    final Map<String, dynamic> open;
    try {
      open = await feedbackService.get('/feedback?status=open');
    } on Exception catch (error) {
      stdout.writeln('Left the saved feedback pictures: $error');
      return;
    }
    final int removedCount = await SavedPictures.onThisMac().removeAllBut({
      for (final item in open['feedback'] as List<dynamic>)
        (item as Map<String, dynamic>)['id'] as String,
    });
    stdout.writeln(
      'Removed the saved pictures of $removedCount items no longer open',
    );
  }

  Future<Map<String, dynamic>> _hookEvent() async =>
      jsonDecode(await utf8.decodeStream(stdin)) as Map<String, dynamic>;

  void _giveBack(HookReply reply) {
    if (reply.output case final output?) stdout.writeln(jsonEncode(output));
    if (reply.wakeNotice case final notice?) {
      stderr.write(notice);
      exitCode = 2;
    }
  }

  /// Runs summarize-said in a process of its own, which outlives this one.
  /// [said] goes as an argument: once a Dart program has read its own stdin to
  /// the end, as that one would have to, what it starts gets none.
  Future<void> _summarizeApart(
    String said, {
    required String at,
    required List<String> feedbackIds,
  }) async {
    final String script = Platform.script.toFilePath();
    await Process.start(Platform.resolvedExecutable, [
      // On the Dart VM the program is its kernel file, not the executable.
      if (script.endsWith('.dill')) script,
      'summarize-said',
      said,
      at,
      ...feedbackIds,
    ], mode: ProcessStartMode.detached);
  }

  Future<void> run(String command, List<String> arguments) async {
    switch ((command, arguments)) {
      case ('feedback-mcp', []):
        await FeedbackMcpServer(
          feedbackService: feedbackService,
          copies: copies,
        ).serveStdio();
      case ('question-hook', []):
        final String? pollMs = Platform.environment['QUESTION_POLL_MS'];
        _giveBack(
          await QuestionHook(
            feedbackService: feedbackService,
            homeFolder: Platform.environment['HOME']!,
            claudeProcessId: parentProcessId(),
            isProcessAlive: isProcessAlive,
            pollEvery: pollMs == null
                ? const Duration(seconds: 5)
                : Duration(milliseconds: int.parse(pollMs)),
          ).hear(await _hookEvent()),
        );
      case ('progress-hook', [final startedFor]):
        _giveBack(
          await ProgressHook(
            feedbackService: feedbackService,
            copies: copies,
            startedFor: startedFor,
            homeFolder: Platform.environment['HOME']!,
            summarizeLater: _summarizeApart,
          ).hear(await _hookEvent()),
        );
      case ('summarize-said', [final said, final at, ...final feedbackIds]):
        await SaidSummarizer(
          feedbackService: feedbackService,
          environment: Platform.environment,
        ).summarize(said, at: at, feedbackIds: feedbackIds);
      case ('record-change-hook', []):
        await ChangeRecordHook(
          folder: path.join(
            Platform.environment['HOME']!,
            '.claude',
            'agent-work',
          ),
        ).note(await _hookEvent());
      case ('test-runner-hook', []):
        _giveBack(
          TestRunnerHook(
            runnerPath: path.join(workbenchRoot, 'scripts', 'timed_test'),
          ).hear(await _hookEvent()),
        );
      case ('factory', _):
        await _runFactory(arguments);
      case ('build-sweep', [] || ['--dry-run']):
        stdout.writeln(DateTime.now().toUtc().toIso8601String());
        await BuildSweep(
          path.join(codeRoot, 'Flutter'),
          running: BuildSweep.runningOnThisMac,
          log: stdout.writeln,
        ).sweep(isDryRun: arguments.isNotEmpty);
        if (arguments.isEmpty) {
          final LeftByDeadRuns left = await const TestRunProcesses()
              .endAbandoned(
                testTimesFolder: TestRunLog.onThisMac().folder.path,
              );
          left.log.forEach(stdout.writeln);
          await _removePicturesOfResolvedFeedback();
        }
      case ('timed-test', _):
        final int testExitCode = await TimedTest(
          workbenchRoot,
          environment: Platform.environment,
          factoryHold: factoryHold,
        ).run(arguments);
        await stdout.flush();
        await stderr.flush();
        // Its watches of signals and of the caller would keep it running.
        exit(testExitCode);
      case ('test-times', [] || ['--hours', _]):
        stdout.writeln(
          TestTimeReport(
            Directory(
              path.join(Platform.environment['HOME']!, '.claude', 'test-times'),
            ),
          ).describe(hours: double.parse(arguments.elementAtOrNull(1) ?? '24')),
        );
      case ('start-sessions', []):
        await startSessions();
      case ('await-arrival', _):
        stdout.writeln(
          await feedbackService.awaitArrival(arguments.firstOrNull ?? ''),
        );
      case ('ship', [final id, ...final apps]):
        final TrainOutcome outcome = await releaseTrain.ship(id, apps: apps);
        // The last line, for the factory to read.
        stdout.writeln(jsonEncode(outcome.toJson()));
        if (!outcome.isLanded) exitCode = 1;
      case ('run-owed-full-suites', []):
        await runOwedFullSuites();
      case ('make', [final id]):
        stdout.writeln(await copies.make(id));
      case ('join', [final id, final other]):
        await copies.join(id, other);
      case ('check', [final id]):
        await copies.check(id);
      case ('check-committed', [final id]):
        await copies.checkCommitted(id);
      case ('changes' || 'changes-so-far', [final id, final since, ...]):
        final earlier = _commitRanges(arguments);
        stdout.writeln(
          jsonEncode(
            command == 'changes'
                ? await copies.landedChanges(id, since: since, earlier: earlier)
                : await copies.changesSoFar(id, since: since, earlier: earlier),
          ),
        );
      case ('unlanded', [final id]):
        stdout.writeln(jsonEncode((await copies.changes(id)).toJson()));
      case ('landing', [final id, final since]):
        final bool hasLanded = await copies.hasLanded(id, since: since);
        stdout.writeln(
          jsonEncode({
            'hasLanded': hasLanded,
            'landedInputs': ?(hasLanded ? copies.landedInputs(id) : null),
          }),
        );
      default:
        stderr.writeln(_usage);
        exitCode = 64;
    }
  }
}

Future<void> main(List<String> arguments) async {
  final String? codeRoot = Platform.environment['FEEDBACK_CODE_ROOT'];
  if (codeRoot == null || arguments.isEmpty) {
    stderr.writeln(_usage);
    exitCode = 64;
    return;
  }
  final httpClient = http.Client();
  try {
    await _Factory(
      codeRoot,
      httpClient,
    ).run(arguments.first, arguments.sublist(1));
  } on CannotLand catch (error) {
    stderr.writeln(error.message);
    // The factory tells by it that the copy, not the factory, is at fault.
    exitCode = 65;
  } on Exception catch (error) {
    stderr.writeln('${DateTime.now().toUtc().toIso8601String()} $error');
    exitCode = 1;
  } finally {
    httpClient.close();
  }
}
