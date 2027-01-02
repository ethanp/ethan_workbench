import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/agents/agent_change_log.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/agents_at_work.dart';
import 'package:workbench/agents/change_hook_check.dart';
import 'package:workbench/agents/deploy_holds.dart';
import 'package:workbench/agents/deploy_requests.dart';
import 'package:workbench/agents/open_agent_sessions.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_errors.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_pipeline.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue_wait.dart';
import 'package:workbench/deploy/deploy_session_persistence.dart';
import 'package:workbench/deploy/ruby_deploy_executor.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/release_train/owed_server_steps.dart';

import 'support/wait_until.dart';

/// Whom each project's deploys wait for, as the test sets it.
class _SetHolds() extends DeployHolds {
  this
    : super(
        agentsAtWork: AgentsAtWork(
          openSessions: OpenAgentSessions(claudeFolder: '/nowhere'),
          changeLog: AgentChangeLog(folder: '/nowhere'),
          changeHookCheck: ChangeHookCheck(claudeFolder: '/nowhere'),
          deployRequests: DeployRequests(),
        ),
      );

  final Map<String, String> blockerOf = {};
  final List<String> requests = [];
  String? problem;

  @override
  Future<void> noteRequest(String sessionId, WorkbenchProject project) async =>
      requests.add('$sessionId ${project.projectId}');

  @override
  Future<AgentWait?> holdOn(String sessionId, WorkbenchProject project) async {
    if (problem case final problem?) throw CannotTellWhoIsUnfinished(problem);
    final String? blocker = blockerOf[project.projectId];
    if (blocker == null) return null;
    return AgentWait(
      projectName: null,
      blockers: [WaitBlocker(name: blocker, state: AgentState.working)],
    );
  }
}

class _ScriptRunner() extends DeployScriptRunner {
  final List<Completer<int>> runs = [];
  Completer<void>? _nextRun;

  Future<void> hasRun(int count) async {
    while (runs.length < count) {
      await (_nextRun ??= Completer<void>()).future;
    }
  }

  @override
  Future<int> runDeploy({
    required String deployRbPath,
    required String projectPath,
    required DeployPlatform platform,
    required bool force,
    required Deploy deploy,
    required void Function(String chunk) onOutput,
    String? exitCodePath,
    String? logPath,
    void Function(int pid)? onStarted,
    void Function(Future<void> Function() cancel)? armCancel,
  }) {
    runs.add(Completer<int>());
    _nextRun?.complete();
    _nextRun = null;
    return runs.last.future;
  }
}

class _MemoryPersistence() extends DeploySessionPersistence {
  List<DeployJob> waitQueue = const [];

  @override
  Future<String> exitCodePathFor(String jobId) async => '/nowhere/$jobId.exit';

  @override
  Future<String> logPathFor(String jobId) async => '/nowhere/$jobId.log';

  @override
  Future<DeploySessionRecord?> read() async => null;

  @override
  Future<void> write(DeploySessionRecord record) async {}

  @override
  Future<void> clear({String? exitCodePath, String? logPath}) async {}

  @override
  Future<List<DeployJob>> readWaitQueue() async => waitQueue;

  @override
  Future<void> writeWaitQueue(List<DeployJob> waiting) async =>
      waitQueue = waiting;
}

void main() {
  late _SetHolds holds;
  late _ScriptRunner scriptRunner;
  late _MemoryPersistence persistence;
  late DeployPipeline pipeline;
  late Directory codeRoot;
  late OwedServerSteps owedServerSteps;

  DeployPipeline newPipeline() => DeployPipeline(
    flutterRoots: const [],
    deployRbPath: '/nowhere/deploy.rb',
    scriptRunner: scriptRunner,
    persistence: persistence,
    deployHolds: holds,
    owedServerSteps: owedServerSteps,
    holdRecheckInterval: const Duration(milliseconds: 20),
    resolveProject: (projectId) async => WorkbenchProject(
      projectId: projectId,
      name: projectId,
      path: '/nowhere/$projectId',
      platforms: {DeployPlatform.macos, DeployPlatform.ios},
    ),
    deployScriptExists: () async => true,
  );

  setUp(() async {
    codeRoot = Directory.systemTemp.createTempSync('deploy_holds');
    owedServerSteps = OwedServerSteps(codeRoot.path);
    holds = _SetHolds();
    scriptRunner = _ScriptRunner();
    persistence = _MemoryPersistence();
    pipeline = newPipeline();
    await pipeline.restorePersistedSession();
  });
  tearDown(() async {
    await pipeline.dispose();
    codeRoot.deleteSync(recursive: true);
  });

  Future<DeployJob> deploy(
    String projectId, {
    String? sessionId,
    bool anyway = false,
    Deploy? deploy,
  }) => pipeline.startDeploy(
    projectId: projectId,
    deploy: deploy ?? Deploy.full(platform: DeployPlatform.macos),
    requestingSessionId: sessionId,
    startsAnyway: anyway,
  );

  /// Time for a deploy to begin that should not. Use [untilBegun] for one that
  /// should.
  Future<void> recheck() =>
      Future<void>.delayed(const Duration(milliseconds: 80));

  Future<void> untilBegun(DeployJob job) => until(
    () => pipeline.activeJob?.jobId == job.jobId,
    what: '${job.projectId} begins',
  );

  test('an app owed a migration does not deploy, even when let go or after a '
      'restart, until the migration has succeeded', () async {
    const migration = 'Flutter/books/db/migrations/002_add.sql';
    owedServerSteps.record(files: [migration], apps: []);
    // Not on main yet, so there is nothing to wait for.
    expect(owedServerSteps.holding('books'), isNull);
    File('${codeRoot.path}/$migration')
      ..createSync(recursive: true)
      ..writeAsStringSync('');

    final DeployJob held = await deploy('books', anyway: true);
    expect(held.status, DeployJobStatus.waiting);
    expect(held.waitingFor, 'the migration $migration to succeed');
    expect(held.queueWait.cause, DeployWaitCause.serverStep);
    expect(pipeline.isIdle, isTrue);
    expect((await deploy('health')).status, DeployJobStatus.queued);
    await scriptRunner.hasRun(1);
    scriptRunner.runs.single.complete(0);
    await until(() => pipeline.isIdle, what: 'the other deploy ends');

    await pipeline.dispose();
    pipeline = newPipeline();
    await pipeline.restorePersistedSession();
    await expectLater(
      owedServerSteps.settle(
        files: [migration],
        apps: [],
        migrate: (_) async => throw StateError('no server'),
        deployServer: () async {},
        deployBankPull: () async {},
      ),
      throwsStateError,
    );
    await recheck();
    expect(scriptRunner.runs, hasLength(1));
    expect(pipeline.waitingQueue.single.jobId, held.jobId);

    await owedServerSteps.settle(
      files: [migration],
      apps: [],
      migrate: (_) async {},
      deployServer: () async {},
      deployBankPull: () async {},
    );
    await scriptRunner.hasRun(2);
    expect(pipeline.activeJob?.jobId, held.jobId);
  });

  test("a session's deploy is held for another's unfinished work and begins "
      'by itself after that', () async {
    holds.blockerOf['books'] = 'Add shelves';
    final DeployJob held = await deploy('books', sessionId: 'shipper');
    expect(held.status, DeployJobStatus.waiting);
    expect(held.hold?.caption, 'Waits for “Add shelves”');

    // Everyone else goes past it.
    final DeployJob other = await deploy('health', sessionId: 'shipper');
    expect(other.status, DeployJobStatus.queued);
    await recheck();
    scriptRunner.runs.single.complete(0);
    await recheck();
    expect(scriptRunner.runs, hasLength(1));
    expect(pipeline.waitingQueue.single.jobId, held.jobId);

    holds.blockerOf.clear();
    await untilBegun(held);
    expect(pipeline.waitingQueue, isEmpty);
    expect(pipeline.activeJob?.isHeld, isFalse);
    await scriptRunner.hasRun(2);
  });

  test('a deploy that waited its turn is held if a session began changing the '
      'app meanwhile', () async {
    await deploy('health');
    final DeployJob next = await deploy('books', sessionId: 'shipper');
    expect(next.isHeld, isFalse);
    holds.blockerOf['books'] = 'Add shelves';
    scriptRunner.runs.single.complete(0);
    await until(
      () => pipeline.waitingQueue.single.isHeld,
      what: 'the next deploy is held',
    );
    await recheck();
    expect(scriptRunner.runs, hasLength(1));
    expect(pipeline.waitingQueue.single.isHeld, isTrue);
  });

  test("a person's deploy is never held, and starts a held one of the same "
      'target', () async {
    holds.blockerOf['books'] = 'Add shelves';
    final DeployJob held = await deploy('books', sessionId: 'shipper');
    final DeployJob started = await deploy('books');
    expect(started.jobId, held.jobId);
    expect(started.status.isActiveRunner, isTrue);
    expect(pipeline.waitingQueue, isEmpty);
  });

  test('one let go waits only for its turn', () async {
    holds.blockerOf['books'] = 'Add shelves';
    await deploy('health');
    final DeployJob held = await deploy('books', sessionId: 'shipper');
    expect(held.isHeld, isTrue);
    expect((await pipeline.startHeldAnyway(held.jobId)).isHeld, isFalse);
    await recheck();
    expect(pipeline.waitingQueue.single.isHeld, isFalse);
    scriptRunner.runs.single.complete(0);
    await untilBegun(held);
    await expectLater(
      pipeline.startHeldAnyway(held.jobId),
      throwsA(isA<DeployJobNotFound>()),
    );
  });

  test('a session may ask not to wait', () async {
    holds.blockerOf['books'] = 'Add shelves';
    final DeployJob job = await deploy(
      'books',
      sessionId: 'shipper',
      anyway: true,
    );
    expect(job.status.isActiveRunner, isTrue);
  });

  test('installing an existing build again takes no source, so it is not '
      'held', () async {
    holds.blockerOf['books'] = 'Add shelves';
    final DeployJob job = await deploy(
      'books',
      sessionId: 'shipper',
      deploy: Deploy.retryingInstall(platform: DeployPlatform.ios),
    );
    expect(job.status.isActiveRunner, isTrue);
  });

  test('a deploy goes ahead and says so when nobody can tell who is '
      'unfinished', () async {
    holds.problem = 'The hook is not installed.';
    final DeployJob job = await deploy('books', sessionId: 'shipper');
    expect(job.status.isActiveRunner, isTrue);
    expect(job.log, contains('Did not wait for other sessions'));
    expect(job.log, contains('The hook is not installed.'));
  });

  test('a second session asking for a held deploy is noted as done and gets '
      'the same one', () async {
    holds.blockerOf['books'] = 'Add shelves';
    final DeployJob held = await deploy('books', sessionId: 'shipper');
    await expectLater(
      deploy('books', sessionId: 'shelves'),
      throwsA(
        isA<DeployAlreadyQueued>().having(
          (error) => error.job.jobId,
          'job',
          held.jobId,
        ),
      ),
    );
    expect(holds.requests, ['shipper books', 'shelves books']);
  });

  test('a held deploy does not keep the daemon from restarting, and is still '
      'held after it', () async {
    holds.blockerOf['books'] = 'Add shelves';
    final DeployJob held = await deploy('books', sessionId: 'shipper');
    expect(pipeline.isIdle, isTrue);
    await pipeline.dispose();

    pipeline = newPipeline();
    // Asked for before the kept ones are back.
    final DeployJob early = await deploy('health', sessionId: 'shipper');
    await pipeline.restorePersistedSession();
    expect(early.status.isActiveRunner, isTrue);
    expect(pipeline.waitingQueue.single.jobId, held.jobId);
    expect(pipeline.waitingQueue.single.isHeld, isTrue);

    holds.blockerOf.clear();
    scriptRunner.runs.single.complete(0);
    await untilBegun(held);
    expect(persistence.waitQueue, isEmpty);
  });
}
