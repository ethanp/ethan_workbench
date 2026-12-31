import 'dart:async';
import 'dart:convert';

import 'package:workbench/agents/open_agent_sessions.dart';
import 'package:workbench/build/build_lock_key.dart';
import 'package:workbench/build/build_locks.dart';
import 'package:workbench/deploy/deploy_checklist.dart';
import 'package:workbench/deploy/deploy_errors.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_pipeline.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue_wait.dart';
import 'package:workbench/deploy/ruby_deploy_executor.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/server/daemon_restart_after_queue.dart';
import 'package:workbench/server/deploy_http_routes.dart';
import 'package:workbench/server/request_origin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

class _ControllableScriptRunner() extends DeployScriptRunner {
  final _starts = <Completer<int>>[];
  Deploy? lastDeploy;

  int get startedCount => _starts.length;

  void completeLatest({int exitCode = 0}) {
    _starts.last.complete(exitCode);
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
    lastDeploy = deploy;
    final completer = Completer<int>();
    _starts.add(completer);
    armCancel?.call(() async {
      if (!completer.isCompleted) completer.complete(130);
    });
    onStarted?.call(9000 + _starts.length);
    onOutput('fake deploy\n');
    return completer.future;
  }
}

WorkbenchProject _project(String id, {String? name}) {
  return WorkbenchProject(
    projectId: id,
    name: name ?? id,
    path: '/tmp/$id',
    platforms: {DeployPlatform.macos, DeployPlatform.ios},
  );
}

void main() {
  late _ControllableScriptRunner scriptRunner;
  late Map<String, WorkbenchProject> projects;
  late DeployPipeline pipeline;
  late BuildLocks buildLocks;

  setUp(() {
    scriptRunner = _ControllableScriptRunner();
    projects = {
      'a': _project('a', name: 'alpha'),
      'b': _project('b', name: 'beta'),
      'c': _project('c', name: 'gamma'),
    };
    buildLocks = BuildLocks();
    pipeline = DeployPipeline(
      flutterRoots: const [],
      deployRbPath: '/tmp/deploy.rb',
      scriptRunner: scriptRunner,
      buildLocks: buildLocks,
      resolveProject: (id) async => projects[id],
      deployScriptExists: () async => true,
    );
  });

  tearDown(() async {
    await pipeline.dispose();
  });

  test('a build with no iPhone to take it ends as a success', () async {
    final job = await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    await pumpEventQueue();
    final ended = pipeline.jobUpdates.firstWhere(
      (update) => update.status.isTerminal,
    );
    scriptRunner.completeLatest(
      exitCode: DeployScriptRunner.notOnPhoneExitStatus,
    );
    final finished = await ended;

    expect(finished.jobId, job.jobId);
    expect(finished.status, DeployJobStatus.notOnPhone);
    expect(finished.status.endedWithoutDeploying, isFalse);
    expect(finished.installStep?.status, DeployChecklistItemStatus.skipped);
    expect(finished.log, contains('not on iPhone'));
  });

  test('two-worker pilot overlaps projects and cancels by job id', () async {
    final pilot = DeployPipeline(
      flutterRoots: const [],
      deployRbPath: '/tmp/deploy.rb',
      scriptRunner: scriptRunner,
      buildLocks: buildLocks,
      resolveProject: (id) async => projects[id],
      deployScriptExists: () async => true,
      workers: 2,
    );
    addTearDown(pilot.dispose);
    final first = await pilot.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    final sameProject = await pilot.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    final second = await pilot.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    await pumpEventQueue();

    expect(pilot.activeJobs.map((job) => job.jobId), [
      first.jobId,
      second.jobId,
    ]);
    expect(pilot.waitingQueue.single.jobId, sameProject.jobId);
    expect(scriptRunner.startedCount, 2);

    expect(await pilot.cancelOngoing(expectedJobId: second.jobId), isTrue);
    expect(
      (await pilot.fetchJob(second.jobId)).status,
      DeployJobStatus.cancelled,
    );
    expect(pilot.activeJobs.single.jobId, first.jobId);
    expect(pilot.waitingQueue.single.jobId, sameProject.jobId);
    expect(await pilot.cancelOngoing(expectedJobId: first.jobId), isTrue);
    expect(pilot.activeJobs.single.jobId, sameProject.jobId);
    expect(await pilot.cancelOngoing(expectedJobId: sameProject.jobId), isTrue);
  });

  test('second start enqueues while first is running', () async {
    final first = await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    expect(first.status, DeployJobStatus.queued);
    await Future<void>.delayed(Duration.zero);
    expect(pipeline.activeJob?.status, DeployJobStatus.running);
    expect(scriptRunner.startedCount, 1);

    final second = await pipeline.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    expect(second.status, DeployJobStatus.waiting);
    expect(pipeline.waitingQueue, hasLength(1));
    expect(pipeline.waitingQueue.single.projectId, 'b');
  });

  group('build lock', () {
    const projectAMacos = BuildLockKey(
      projectId: 'a',
      platform: DeployPlatform.macos,
    );

    test('a deploy waits while a local run builds the same project', () async {
      final localRunBuild = buildLocks.request(
        key: projectAMacos,
        purpose: BuildPurpose.localRun,
        requestedBy: 'Claude session local_aaa (MCP)',
      );

      await pipeline.startDeploy(
        projectId: 'a',
        deploy: Deploy.full(platform: DeployPlatform.macos),
        requestedBy: 'Workbench app',
      );
      await Future<void>.delayed(Duration.zero);

      expect(scriptRunner.startedCount, 0);
      expect(pipeline.activeJob, isNull);
      expect(pipeline.waitingQueue.single.projectId, 'a');
      expect(
        pipeline.waitingQueue.single.waitingForBuild,
        contains('Claude session local_aaa'),
      );
      expect(buildLocks.statuses.single.holder, localRunBuild);

      localRunBuild.release();
      await Future<void>.delayed(Duration.zero);

      expect(scriptRunner.startedCount, 1);
      expect(pipeline.activeJob?.status, DeployJobStatus.running);
    });

    test('a locked target does not occupy the deploy runner', () async {
      final localRunBuild = buildLocks.request(
        key: projectAMacos,
        purpose: BuildPurpose.localRun,
        requestedBy: 'local run',
      );
      await pipeline.startDeploy(
        projectId: 'a',
        deploy: Deploy.full(platform: DeployPlatform.macos),
      );
      final unrelated = await pipeline.startDeploy(
        projectId: 'b',
        deploy: Deploy.full(platform: DeployPlatform.ios),
      );
      expect(pipeline.activeJob?.jobId, unrelated.jobId);
      expect(pipeline.waitingQueue.single.projectId, 'a');
      localRunBuild.release();
    });

    test('a deploy for another platform does not wait', () async {
      buildLocks.request(
        key: projectAMacos,
        purpose: BuildPurpose.localRun,
        requestedBy: 'someone',
      );

      await pipeline.startDeploy(
        projectId: 'a',
        deploy: Deploy.full(platform: DeployPlatform.ios),
      );
      await Future<void>.delayed(Duration.zero);

      expect(scriptRunner.startedCount, 1);
    });

    test('a running deploy holds the lock until it finishes', () async {
      await pipeline.startDeploy(
        projectId: 'a',
        deploy: Deploy.full(platform: DeployPlatform.macos),
        requestedBy: 'workbench CLI',
      );
      await Future<void>.delayed(Duration.zero);

      expect(buildLocks.statuses.single.holder.requestedBy, 'workbench CLI');

      scriptRunner.completeLatest();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(buildLocks.statuses, isEmpty);
    });

    test('cancelling a deploy that waits never runs it', () async {
      final localRunBuild = buildLocks.request(
        key: projectAMacos,
        purpose: BuildPurpose.localRun,
        requestedBy: 'someone',
      );
      await pipeline.startDeploy(
        projectId: 'a',
        deploy: Deploy.full(platform: DeployPlatform.macos),
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        pipeline.cancelWaiting(pipeline.waitingQueue.single.jobId),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);

      expect(scriptRunner.startedCount, 0);
      expect(pipeline.waitingQueue, isEmpty);
      expect(buildLocks.statuses.single.holder, localRunBuild);
      expect(buildLocks.statuses.single.waiting, isEmpty);
    });
  });

  test('finish promotes next waiting job', () async {
    await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    await Future<void>.delayed(Duration.zero);
    await pipeline.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    expect(pipeline.waitingQueue, hasLength(1));

    scriptRunner.completeLatest();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(pipeline.waitingQueue, isEmpty);
    expect(pipeline.activeJob?.projectId, 'b');
    expect(pipeline.activeJob?.status.isActiveRunner, isTrue);
    expect(scriptRunner.startedCount, 2);
  });

  test('reorder waiting job then promote uses new order', () async {
    await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    await Future<void>.delayed(Duration.zero);
    final second = await pipeline.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    final third = await pipeline.startDeploy(
      projectId: 'c',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    expect(pipeline.waitingQueue.map((job) => job.jobId), [
      second.jobId,
      third.jobId,
    ]);

    expect(pipeline.moveWaitingJob(jobId: third.jobId, toIndex: 0), isTrue);
    expect(pipeline.waitingQueue.map((job) => job.jobId), [
      third.jobId,
      second.jobId,
    ]);

    scriptRunner.completeLatest();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(pipeline.activeJob?.projectId, 'c');
    expect(pipeline.waitingQueue.single.jobId, second.jobId);
  });

  test('cancel removes waiting job', () async {
    await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    await Future<void>.delayed(Duration.zero);
    final waiting = await pipeline.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    expect(pipeline.cancelWaiting(waiting.jobId), isTrue);
    expect(pipeline.waitingQueue, isEmpty);
    expect(pipeline.cancelWaiting(waiting.jobId), isFalse);
  });

  test('an individual request promotes the same fleet job', () async {
    await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    final firstBulk = await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.ios, batchId: 'fleet'),
    );
    final secondBulk = await pipeline.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios, batchId: 'fleet'),
    );

    final promoted = await pipeline.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );

    expect(promoted.jobId, secondBulk.jobId);
    expect(pipeline.waitingQueue.map((job) => job.jobId), [
      secondBulk.jobId,
      firstBulk.jobId,
    ]);
    expect(scriptRunner.startedCount, 1);
  });

  test(
    'a request during a fleet redeploy waits only for the build running',
    () async {
      Future<DeployJob> ask(String id, {String? batchId}) =>
          pipeline.startDeploy(
            projectId: id,
            deploy: Deploy.full(
              platform: DeployPlatform.macos,
              batchId: batchId,
            ),
          );
      await ask('a', batchId: 'fleet');
      await ask('b', batchId: 'fleet');
      final request = await ask('c');
      expect(pipeline.waitingQueue.first.jobId, request.jobId);
      expect(
        pipeline.waitingQueue.first.queueWait.cause,
        DeployWaitCause.worker,
      );

      final began = pipeline.jobUpdates.firstWhere(
        (job) => job.jobId == request.jobId && job.dispatchedAt != null,
      );
      scriptRunner.completeLatest();
      final DeployJob started = await began;

      expect(
        started.queueWait.waitedOn(DeployWaitCause.worker),
        started.dispatchedAt!.difference(started.createdAt),
      );
      expect(started.queueWait.cause, isNull);
    },
  );

  test(
    'explicit newer inputs keep one follow-up behind an active deploy',
    () async {
      final running = await pipeline.startDeploy(
        projectId: 'a',
        deploy: Deploy.full(platform: DeployPlatform.macos),
      );
      final next = await pipeline.startDeploy(
        projectId: 'a',
        deploy: Deploy.full(
          platform: DeployPlatform.macos,
          desiredSourceHash: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        ),
      );
      final newest = await pipeline.startDeploy(
        projectId: 'a',
        deploy: Deploy.full(
          platform: DeployPlatform.macos,
          desiredSourceHash: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        ),
      );
      expect(next.jobId, isNot(running.jobId));
      expect(newest.jobId, next.jobId);
      expect(
        pipeline.waitingQueue.single.asDeploy.desiredSourceHash,
        'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      );
    },
  );

  test('duplicate waiting throws DeployAlreadyQueued', () async {
    await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    await Future<void>.delayed(Duration.zero);
    await pipeline.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    expect(
      () => pipeline.startDeploy(
        projectId: 'b',
        deploy: Deploy.full(platform: DeployPlatform.ios),
      ),
      throwsA(isA<DeployAlreadyQueued>()),
    );
  });

  test('became idle after the last waiting job finishes', () async {
    var idleNotifications = 0;
    final idlePipeline = DeployPipeline(
      flutterRoots: const [],
      deployRbPath: '/tmp/deploy.rb',
      scriptRunner: scriptRunner,
      resolveProject: (id) async => projects[id],
      deployScriptExists: () async => true,
      onBecameIdle: () => idleNotifications++,
    );
    addTearDown(idlePipeline.dispose);

    await idlePipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    await Future<void>.delayed(Duration.zero);
    expect(idlePipeline.isIdle, isFalse);

    scriptRunner.completeLatest();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(idlePipeline.isIdle, isTrue);
    expect(idleNotifications, 1);
  });

  test('same active project+platform returns the running job', () async {
    final first = await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    await Future<void>.delayed(Duration.zero);
    final again = await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    expect(again.jobId, first.jobId);
    expect(pipeline.waitingQueue, isEmpty);
  });

  test('cancel ongoing fails that deploy and promotes the next', () async {
    final updates = <DeployJob>[];
    final subscription = pipeline.jobUpdates.listen(updates.add);
    addTearDown(subscription.cancel);

    await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    await Future<void>.delayed(Duration.zero);
    await pipeline.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    expect(pipeline.activeJob?.projectId, 'a');
    expect(pipeline.waitingQueue, hasLength(1));

    expect(await pipeline.cancelOngoing(), isTrue);

    expect(pipeline.activeJob?.projectId, 'b');
    expect(pipeline.activeJob?.status.isActiveRunner, isTrue);
    expect(pipeline.waitingQueue, isEmpty);
    expect(
      updates.any(
        (job) =>
            job.projectId == 'a' &&
            job.status == DeployJobStatus.cancelled &&
            job.log.contains('Deploy cancelled'),
      ),
      isTrue,
    );
    expect(await pipeline.cancelOngoing(), isTrue);
  });

  test('named cancel leaves a promoted successor running', () async {
    final router = Router();
    DeployHttpRoutes(
      deployPipeline: pipeline,
      restartAfterQueue: DaemonRestartAfterQueue(
        isIdle: () => false,
        compileProblem: () async => null,
        restartDaemon: () {},
      ),
      requestOrigin: RequestOrigin(
        openSessions: OpenAgentSessions(claudeFolder: ''),
      ),
    ).mount(router);
    Future<Response> cancel(String id) => router(
      Request('DELETE', Uri.parse('http://localhost/jobs/$id/cancel')),
    );

    final first = await pipeline.startDeploy(
      projectId: 'a',
      deploy: Deploy.full(platform: DeployPlatform.macos),
    );
    await Future<void>.delayed(Duration.zero);
    final next = await pipeline.startDeploy(
      projectId: 'b',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );
    final waiting = await pipeline.startDeploy(
      projectId: 'c',
      deploy: Deploy.full(platform: DeployPlatform.ios),
    );

    final removed = await cancel(waiting.jobId);
    expect(removed.statusCode, 200);
    expect(jsonDecode(await removed.readAsString()), {
      'ok': true,
      'removedFromQueue': true,
    });
    expect(pipeline.waitingQueue.map((job) => job.jobId), [next.jobId]);
    expect(pipeline.activeJob?.jobId, first.jobId);

    final nextRunning = pipeline.jobUpdates.firstWhere(
      (job) => job.jobId == next.jobId && job.status == DeployJobStatus.running,
    );
    scriptRunner.completeLatest();
    await nextRunning;

    final stale = await cancel(first.jobId);
    expect(stale.statusCode, 404);
    expect(pipeline.activeJob?.jobId, next.jobId);
    expect(pipeline.activeJob?.status, DeployJobStatus.running);

    final cancelled = await cancel(next.jobId);
    expect(cancelled.statusCode, 200);
    expect(jsonDecode(await cancelled.readAsString()), {
      'ok': true,
      'removedFromQueue': false,
    });
    expect(pipeline.activeJob?.jobId, next.jobId);
    expect(pipeline.activeJob?.status, DeployJobStatus.cancelled);
    expect(pipeline.activeJob?.exitCode, 130);
  });

  test('install retry skips the build', () async {
    final deploy = Deploy.retryingInstall(platform: DeployPlatform.ios);
    final job = await pipeline.startDeploy(projectId: 'a', deploy: deploy);
    await Future<void>.delayed(Duration.zero);

    expect(job.asDeploy.modeLabel, 'Retry install');
    expect(job.checklist.map((item) => item.id), ['installing', 'recording']);
    expect(job.checklist.first.label, 'Install on iPhone');
    final arguments = <String>[];
    scriptRunner.lastDeploy?.install.addScriptArguments(arguments);
    expect(arguments, ['--from-install']);
  });
}
