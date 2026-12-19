import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/build/build_lock_key.dart';
import 'package:workbench/build/build_locks.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/run/flutter_run_device.dart';
import 'package:workbench/run/local_run_state.dart';

const _workoutsMacos = BuildLockKey(
  projectId: 'workouts',
  platform: DeployPlatform.macos,
);

BuildClaim _request(
  BuildLocks buildLocks,
  String requestedBy, {
  BuildLockKey key = _workoutsMacos,
  BuildPurpose purpose = BuildPurpose.localRun,
}) => buildLocks.request(key: key, purpose: purpose, requestedBy: requestedBy);

void main() {
  late BuildLocks buildLocks;

  setUp(() => buildLocks = BuildLocks());

  test('a build nobody else is building holds the lock at once', () async {
    final claim = _request(buildLocks, 'Workbench app');

    expect(claim.isHeld, isTrue);
    expect(await claim.waitUntilHeld(), isTrue);
  });

  test('a second build waits until the first releases', () async {
    final first = _request(buildLocks, 'Claude session local_aaa (MCP)');
    final second = _request(
      buildLocks,
      'Workbench app',
      purpose: BuildPurpose.deploy,
    );

    expect(second.isHeld, isFalse);
    var secondHeld = false;
    unawaited(second.waitUntilHeld().then((_) => secondHeld = true));
    await Future<void>.delayed(Duration.zero);
    expect(secondHeld, isFalse);

    first.release();
    await Future<void>.delayed(Duration.zero);

    expect(secondHeld, isTrue);
    expect(second.isHeld, isTrue);
    expect(first.isHeld, isFalse);
  });

  test('waiting builds get the lock in the order they asked', () async {
    final first = _request(buildLocks, 'first');
    final second = _request(buildLocks, 'second');
    final third = _request(buildLocks, 'third');

    first.release();
    expect(second.isHeld, isTrue);
    expect(third.isHeld, isFalse);

    second.release();
    expect(third.isHeld, isTrue);
  });

  test('a waiting build that gives up never holds the lock', () async {
    final first = _request(buildLocks, 'first');
    final second = _request(buildLocks, 'second');
    final third = _request(buildLocks, 'third');

    second.release();
    expect(await second.waitUntilHeld(), isFalse);
    expect(first.isHeld, isTrue);

    first.release();
    expect(third.isHeld, isTrue);
    expect(second.isHeld, isFalse);
  });

  test('releasing twice does not hand the lock on twice', () {
    final first = _request(buildLocks, 'first');
    final second = _request(buildLocks, 'second');
    final third = _request(buildLocks, 'third');

    first.release();
    first.release();

    expect(second.isHeld, isTrue);
    expect(third.isHeld, isFalse);
  });

  test('other projects and other platforms build at the same time', () {
    final workoutsMacos = _request(buildLocks, 'one');
    final workoutsIos = _request(
      buildLocks,
      'two',
      key: const BuildLockKey(
        projectId: 'workouts',
        platform: DeployPlatform.ios,
      ),
    );
    final financesMacos = _request(
      buildLocks,
      'three',
      key: const BuildLockKey(
        projectId: 'finances',
        platform: DeployPlatform.macos,
      ),
    );

    expect(workoutsMacos.isHeld, isTrue);
    expect(workoutsIos.isHeld, isTrue);
    expect(financesMacos.isHeld, isTrue);
  });

  test('the iPhone and the Simulator build the same directory', () {
    expect(FlutterRunDevice.iphone.platform, DeployPlatform.ios);
    expect(FlutterRunDevice.meSim.platform, DeployPlatform.ios);
    expect(FlutterRunDevice.macos.platform, DeployPlatform.macos);
  });

  test('statuses name the holder and everyone waiting, in order', () {
    final holder = _request(buildLocks, 'Claude session local_aaa (MCP)');
    _request(buildLocks, 'Workbench app', purpose: BuildPurpose.deploy);
    _request(buildLocks, 'workbench CLI');

    final status = buildLocks.statuses.single.toJson();

    expect(status['label'], 'workouts macOS');
    expect(
      (status['holder'] as Map)['description'],
      'local run for Claude session local_aaa (MCP)',
    );
    expect(
      (status['waiting'] as List).map((claim) => (claim as Map)['description']),
      ['deploy for Workbench app', 'local run for workbench CLI'],
    );
    holder.release();
    expect(
      (buildLocks.statuses.single.toJson()['holder'] as Map)['description'],
      'deploy for Workbench app',
    );
  });

  test('a lock nobody holds or wants is not listed', () {
    _request(buildLocks, 'Workbench app').release();

    expect(buildLocks.statuses, isEmpty);
  });

  test('the waiting notice names the holder and who is ahead', () {
    _request(buildLocks, 'Claude session local_aaa (MCP)');
    _request(buildLocks, 'someone');
    final waiting = _request(buildLocks, 'Workbench app');

    final notice = buildLocks.waitingNotice(waiting);

    expect(notice, contains('workouts macOS build lock'));
    expect(notice, contains('Claude session local_aaa (MCP)'));
    expect(notice, contains('1 more waiting ahead'));
  });

  group('a local run is done building', () {
    LocalRunState runIn(LocalRunStatus status, {bool ready = false}) =>
        LocalRunState(status: status, log: '', readyForKeyCommands: ready);

    test('once the app is up', () {
      expect(runIn(LocalRunStatus.running, ready: true).isDoneBuilding, isTrue);
    });

    test('or once the run ended before it came up', () {
      for (final status in [
        LocalRunStatus.exited,
        LocalRunStatus.failed,
        LocalRunStatus.idle,
      ]) {
        expect(runIn(status).isDoneBuilding, isTrue, reason: status.name);
      }
    });

    test('not while starting or tearing the build down', () {
      expect(runIn(LocalRunStatus.starting).isDoneBuilding, isFalse);
      expect(runIn(LocalRunStatus.stopping).isDoneBuilding, isFalse);
    });
  });

  group('requester names', () {
    test('a Claude session is named by its id prefix', () {
      expect(
        BuildRequester.forProcess(
          entryPoint: 'MCP',
          environment: {
            'CLAUDE_CODE_HOST_SESSION_ID':
                'local_3fcbe2aa-1111-2222-3333-444444444444',
          },
        ),
        'Claude session local_3fcbe2 (MCP)',
      );
    });

    test('outside a session the entry point names the process', () {
      expect(
        BuildRequester.forProcess(entryPoint: 'CLI', environment: {}),
        'workbench CLI',
      );
    });

    test('a request with no name is an unknown client', () {
      expect(BuildRequester.fromHeader(null), BuildRequester.unknownClient);
      expect(BuildRequester.fromHeader('  '), BuildRequester.unknownClient);
    });
  });
}
