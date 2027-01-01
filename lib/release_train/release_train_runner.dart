import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;

import '../deploy/deploy_platform.dart';
import '../finishing/shipped_change.dart';
import 'affected_checks.dart';
import 'check_failure.dart';
import 'exclusive_file_lock.dart';
import 'failed_checks.dart';
import 'feedback_copies.dart';
import 'flaky_tests.dart';
import 'owed_server_steps.dart';
import 'git_checkout.dart';
import 'json_lines.dart';
import 'mac_load.dart';
import 'native_build_changes.dart';
import 'owed_landings.dart';
import 'owed_full_suites.dart';
import 'train_check.dart';
import 'train_progress_folder.dart';
import 'train_queue.dart';

/// Builds are left to run alone; other checks go two packages at a time.

/// A rider on the train and the commits it has on the staging copy.
class const _Stacked({
  required final QueuedRider rider,
  required final List<({CommitRange range, List<String> files})> ranges,
});

/// The staging copy with the riders' commits on it. [behind] are those left
/// waiting for riders in this stack.
class _Train({
  required final String folder,
  required var List<_Stacked> stacked,
  required final List<QueuedRider> behind,
});

/// How cherry-picking one rider went.
class const _Picked({
  final _Stacked? stacked,
  final String? unfinishedEdits,
  final String? conflictsIn,
  final String? error,
});

/// How a train's first failing check was settled: against [rider], or against
/// main itself when there is none.
class const _Failure({
  required final TrainCheck check,
  final QueuedRider? rider,
});

/// What queuing one app on one platform came to.
class const _QueuedDeploy({
  required final String appId,
  required final String platform,

  /// Null when Workbench made no job, or it was not queued.
  final String? jobId,

  /// Why it could not be queued.
  final String? failure,
}) {
  String get target => '$appId $platform';

  /// An install on the phone during a workout stops the Watch recording, so
  /// the factory does this one once no workout is open.
  bool get waitsForAnyWorkout => appId == 'workouts' && platform == 'ios';
}

/// The deploys one rider waits for: those of the apps it reaches, which it may
/// share with other riders.
class const _Shipment(final List<_QueuedDeploy> deploys) {
  List<String> get jobIds => [for (final deploy in deploys) ?deploy.jobId];

  List<UnqueuedDeploy> get notQueued => [
    for (final deploy in deploys)
      if (deploy.failure != null)
        UnqueuedDeploy(
          appId: deploy.appId,
          platform: DeployPlatform.values.byName(deploy.platform),
        ),
  ];

  List<String> get afterAnyWorkout => [
    for (final deploy in deploys)
      if (deploy.waitsForAnyWorkout) deploy.target,
  ];

  String get said {
    final List<String> queued = [
      for (final deploy in deploys)
        if (deploy.failure == null && !deploy.waitsForAnyWorkout) deploy.target,
    ];
    final List<String> refused = [
      for (final deploy in deploys)
        if (deploy.failure != null) '${deploy.target} (${deploy.failure})',
    ];
    return [
      if (queued.isNotEmpty) 'Queued to deploy: ${queued.join(', ')}.',
      if (jobIds.isNotEmpty)
        'Wait for them with `Flutter/workbench/scripts/workbench wait ${jobIds.join(' ')}`, not a loop of your own.',
      if (refused.isNotEmpty) 'Not queued yet: ${refused.join(', ')}.',
      if (afterAnyWorkout.isNotEmpty)
        'Deploy yourself, waiting for any open workout: ${afterAnyWorkout.join(', ')}.',
    ].join(' ');
  }
}

/// A check of [check] that an overloaded Mac kept from saying anything.
class const _NoVerdict(final TrainCheck check) implements Exception;

/// Ships what feedback sessions committed in their copies, everything waiting
/// in one go: stacked on main, checked once as a whole, landed, and each app
/// deployed once. Each rider's answer names only the deploys of the apps it
/// reaches, so that another's failed deploy or open workout does not hold it.
///
/// There is no service. Each [ship] waits. Whichever holds the train's lock
/// ships all that is queued, and the others find their answer when the lock
/// reaches them. What arrives during a run goes on the next one.
///
/// A pass is remembered with the committed code it ran on, so that stacking
/// again, or a train started again, re-runs only what reads code that changed
/// since. Which rider broke a check is found by running just the test files
/// that failed.
///
/// A rider goes back only for what has landed or its own checks. It keeps its
/// place in the queue while riders ahead of it, which it conflicts with, are
/// still on their way, or `Active/` has unfinished edits to its files.
///
/// Every failed run of a check is kept (see [FailedChecks]), and what it said
/// goes to whoever it sends back, or ships after it passed on rerun. A test
/// that fails and then passes on the same code is flaky: feedback is filed to
/// get it fixed, and the riders go on (see [FlakyTests]).
///
/// Only an app whose own code changed, or that a rider asks for, is deployed.
/// One that just takes a changed shared package is analyzed, and gets the
/// change with its next deploy.
///
/// Nothing lands while a check fails. When main itself fails one, the first
/// rider is sent to fix it and the rest wait in the queue until it has. One
/// that no train has tried since is tried once first, in case it brings the
/// fix.
class ReleaseTrainRunner(
  final FeedbackCopies copies, {

  /// Null when [check] passes on the code in [folder]; [progressFile] is where
  /// it says how far its files are, and [onFailedBeforeRerun] hears what the
  /// one run failed with before it ran files again.
  required final Future<FailedRun?> Function(
    TrainCheck check,
    String folder, {
    String? progressFile,
    void Function(FailedBeforeRerun earlier)? onFailedBeforeRerun,
  })
  runCheck,

  /// Resolves the dependencies of the package in [folder], writing its lock
  /// file. False when pub could not.
  required final Future<bool> Function(String folder) resolveDependencies,

  /// Runs `dart format` on [files], by their paths under [folder]. One that
  /// does not parse is left for the checks to fail.
  required final Future<void> Function(String folder, List<String> files)
  formatDartFiles,

  /// Puts one app in Workbench's deploy queue and resolves to the job's id.
  required final Future<String?> Function(String appId, String platform) deploy,
  required final Future<void> Function(List<FlakyTest> tests) fileFlakyTests,

  /// Files feedback that a whole suite fails, unless one so headed is open.
  required final Future<void> Function({
    required String heading,
    required String app,
    required String message,
  })
  fileFailedSuite,

  /// Why no new work may start, or null.
  required final Future<String?> Function() holdReason,

  /// The ids of the feedback the user marked urgent, as it is now.
  required final Future<Set<String>> Function() urgentFeedbackIds,

  /// Why a campaign's limits hold [rider] back, or null.
  final Future<String?> Function(QueuedRider rider)? campaignRefusal,
  final MacLoad Function() macLoad = MacLoad.now,
  final Duration easeCheckEvery = const Duration(seconds: 30),
  final void Function(String line)? writeLine,
  final Duration retryAfter = const Duration(seconds: 15),
}) {
  /// How long a pass stands in for running the check again on the same code.
  static const _passHoldsFor = Duration(hours: 3);

  /// How long riders wait for the one sent to fix main before another is sent.
  static const _fixMayTake = Duration(hours: 1);

  late final TrainQueue queue = TrainQueue(copies.root);
  late final OwedServerSteps owedServerSteps = OwedServerSteps(copies.codeRoot);
  late final FailedChecks failedChecks = FailedChecks(queue.folder);
  late final TrainProgressFolder progress = TrainProgressFolder(queue.folder);
  late final OwedFullSuites owedFullSuites = OwedFullSuites(queue.folder);
  late final OwedLandings owedLandings = OwedLandings(queue.folder);
  late final FlakyTests flakyTests = FlakyTests(
    queue.folder,
    fileFlakyTests: fileFlakyTests,
    log: _log,
  );

  /// By check, its last failed run. A check and the run of just its failed
  /// files are one.
  final Map<String, KeptFailure> _lastFailure = {};

  /// The copies on the train under way.
  List<String> _aboard = const [];

  /// What failed on this train and then passed on rerun.
  final List<String> _passedOnRerun = [];

  /// The deploy jobs the train under way has queued.
  final List<String> _queuedJobIds = [];

  void _log(String line) => (writeLine ?? stdout.writeln)(line);

  File _resultFile(String name) =>
      File(path.join(queue.folder, 'results', '$name.json'));
  File get _brokenMainFile => File(path.join(queue.folder, 'broken_main.json'));
  late final JsonLines _passes = JsonLines(
    path.join(queue.folder, 'passed_checks.jsonl'),
  );
  late final JsonLines _putOff = JsonLines(
    path.join(queue.folder, 'put_off_checks.jsonl'),
  );

  /// Past this many, a check that keeps running out of time is judged as any
  /// other: by then it hangs, however busy the Mac is.
  static const _trainsPutOffAtMost = 2;

  /// Queues what the copy of [id] has committed and resolves once a train has
  /// taken it. [apps] are the project ids to deploy even if only a shared
  /// package changed under them.
  Future<TrainOutcome> ship(String id, {List<String> apps = const []}) async {
    final String name = copies.copyNameOf(id);
    await _join(name, apps);
    String? toldWaitingFor;
    while (queue.isQueued(name)) {
      final ExclusiveFileLock lock = await ExclusiveFileLock.take(
        path.join(queue.folder, 'lock'),
      );
      try {
        if (queue.isQueued(name) && await _isRunDue()) await _runOnce();
      } finally {
        await lock.release();
      }
      final String? waitingFor = queue.riderNamed(name)?.waitingFor;
      if (waitingFor != null && waitingFor != toldWaitingFor) {
        toldWaitingFor = waitingFor;
        _log('$name: $waitingFor');
      }
      if (queue.isQueued(name)) await Future<void>.delayed(retryAfter);
    }
    return TrainOutcome.fromJson(
      jsonDecode(_resultFile(name).readAsStringSync()) as Map<String, dynamic>,
    );
  }

  Map<String, dynamic>? _readBrokenMain() => _brokenMainFile.existsSync()
      ? jsonDecode(_brokenMainFile.readAsStringSync()) as Map<String, dynamic>
      : null;

  /// What is known of main failing a check, while main has not moved and a fix
  /// may still come.
  Future<Map<String, dynamic>?> _brokenMain() async {
    final Map<String, dynamic>? broken = _readBrokenMain();
    if (broken == null) return null;
    final int age =
        DateTime.now().millisecondsSinceEpoch - (broken['at'] as int);
    return age < _fixMayTake.inMilliseconds && broken['mains'] == await _mains()
        ? broken
        : null;
  }

  Future<String> _headOf(String folder) =>
      GitCheckout(folder).run(['rev-parse', 'HEAD']);

  Future<String> _mains() async => (await Future.wait([
    for (final repo in copies.repos())
      _headOf(path.join(copies.codeRoot, repo)),
  ])).join(' ');

  /// Whether a train now could get anywhere: some rider is clear of unfinished
  /// edits, and, while main is broken, one of those is the fixer or untried.
  Future<bool> _isRunDue() async {
    final List<QueuedRider> clear = [];
    for (final rider in _queued()) {
      String? edits;
      try {
        edits = await _unfinishedEdits(rider);
      } on GitFailure {
        // A broken copy is for the train to find and answer.
        edits = null;
      }
      _noteWait(rider, edits);
      if (edits == null) clear.add(rider);
    }
    final Map<String, dynamic>? broken = await _brokenMain();
    if (broken == null) return clear.isNotEmpty;
    return clear.any(
      (rider) =>
          rider.name == broken['fixer'] ||
          !(broken['tried'] as List<dynamic>).contains(rider.queuing),
    );
  }

  /// Records on the queued rider what holds it, or null, keeping its place.
  void _noteWait(QueuedRider rider, String? waitingFor) {
    final QueuedRider? queued = queue.riderNamed(rider.name);
    if (queued?.queuedAt != rider.queuedAt ||
        queued!.waitingFor == waitingFor) {
      return;
    }
    queue.save(
      QueuedRider(
        name: queued.name,
        apps: queued.apps,
        heads: queued.heads,
        checks: queued.checks,
        queuedAt: queued.queuedAt,
        waitingFor: waitingFor,
      ),
    );
  }

  Future<void> _join(String name, List<String> apps) async {
    final String folder = path.join(copies.root, name);
    final Map<String, RiderCommits> heads = {};
    final List<String> changed = [];
    for (final repo in copies.repos()) {
      final String copy = path.join(folder, repo);
      if (!Directory(copy).existsSync()) continue;
      final git = GitCheckout(copy);
      if ((await git.run(['status', '--porcelain'])).isNotEmpty) {
        throw CannotLand('Commit these in the copy first: $copy');
      }
      final String main = await _headOf(path.join(copies.codeRoot, repo));
      final String head = await git.run(['rev-parse', 'HEAD']);
      final String base = await git.run(['merge-base', head, main]);
      if (base == head) continue;
      heads[repo] = RiderCommits(base: base, head: head);
      changed.addAll([
        for (final file in await _filesBetween(repo, base, head))
          path.join(repo, file),
      ]);
    }
    // The builds are as far as the copy tells them: the train resolves the
    // dependencies and decides again.
    final AffectedChecks affected = AffectedChecks.of(
      folder,
      changed,
      asked: apps,
      before: BeforeChange(
        textOf: _textsAt(folder, {
          for (final MapEntry(key: repo, value: commits) in heads.entries)
            repo: commits.base,
        }),
      ),
    );
    if (_resultFile(name).existsSync()) _resultFile(name).deleteSync();
    queue.save(
      QueuedRider(
        name: name,
        apps: apps,
        heads: heads,
        checks: affected.checks,
        queuedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
  }

  /// First come first, but a fix for main goes under the others, so that they
  /// are checked on top of it.
  List<QueuedRider> _queued() {
    final Object? fixer = _readBrokenMain()?['fixer'];
    String placeOf(QueuedRider rider) =>
        '${rider.name == fixer ? 0 : 1} ${rider.queuedAt}';
    return queue.riders()
      ..sort((left, right) => placeOf(left).compareTo(placeOf(right)));
  }

  void _answer(QueuedRider rider, TrainOutcome outcome) {
    _resultFile(rider.name)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(outcome.toJson()));
    queue.remove(rider.name);
    _log('${rider.name}: ${outcome.message}');
  }

  void _sendBack(QueuedRider rider, String why, {required String cause}) =>
      _answer(
        rider,
        TrainOutcome(
          isLanded: false,
          message: 'Not shipped: $why',
          cause: cause,
        ),
      );

  /// Runs [action] and notes what it took in timings.jsonl, to see what is worth
  /// speeding up.
  Future<T> _timed<T>(
    String step,
    Future<T> Function() action, {
    Map<String, Object> noted = const {},
  }) async {
    final startedAt = DateTime.now().toUtc();
    // The busier of the two, as the one-minute load lags behind what starts.
    final double loadAtStart = oneMinuteLoad();
    final int memoryPressureAtStart = macLoad().memoryPressure;
    T? outcome;
    try {
      return outcome = await action();
    } finally {
      final double seconds =
          (DateTime.now().difference(startedAt).inMilliseconds / 100).round() /
          10;
      JsonLines(path.join(queue.folder, 'timings.jsonl')).append([
        {
          'at': startedAt.toIso8601String(),
          'step': step,
          'seconds': seconds,
          'load': max(loadAtStart, oneMinuteLoad()),
          // All an estimate can know beforehand: replaying one against `load`
          // would hand it the load the step itself went on to cause.
          'loadAtStart': loadAtStart,
          'memoryPressure': max(
            memoryPressureAtStart,
            macLoad().memoryPressure,
          ),
          if (outcome case final bool passed) 'passed': passed,
          ...noted,
        },
      ]);
      _log('$step: ${seconds}s');
    }
  }

  List<Map<String, dynamic>> _recentPasses() => [
    for (final pass in _passes.read())
      if (DateTime.now().millisecondsSinceEpoch - (pass['at'] as int) <
          _passHoldsFor.inMilliseconds)
        pass,
  ];

  void _rememberPass(String? inputs) {
    if (inputs == null) return;
    _passes.append([
      {'inputs': inputs, 'at': DateTime.now().millisecondsSinceEpoch},
    ]);
  }

  /// The check by name with the committed code it reads, or null like
  /// [_treesReadBy].
  Future<String?> inputsOf(TrainCheck check, String folder) async {
    final List<String>? trees = await _treesReadBy(check, folder);
    return trees == null ? null : _passKey(check, trees);
  }

  /// A pass of some of a suite's files does not stand for the whole of it.
  static String _passKey(TrainCheck check, List<String> trees) =>
      [check.label, ...?check.files, ...trees].join(' ');

  /// The committed code the check reads in [folder]: the packages it takes by
  /// path, or the whole repo for node tests, whose scripts import across
  /// folders. Null when some of that is in no repo, so no pass can stand for it.
  Future<List<String>?> _treesReadBy(TrainCheck check, String folder) async {
    final List<String> repos = copies.repos();
    final List<String?> trees = await Future.wait([
      for (final package in check.needs ?? [check.folder])
        () async {
          final String? repo = repos
              .where((each) => package == each || package.startsWith('$each/'))
              .firstOrNull;
          if (repo == null) return null;
          final String within = check.needs == null || package == repo
              ? ''
              : package.substring(repo.length + 1);
          try {
            return await GitCheckout(path.join(folder, repo))
                .run(['rev-parse', 'HEAD:$within']);
          } on GitFailure {
            return null;
          }
        }(),
    ]);
    return trees.contains(null) ? null : trees.cast<String>();
  }

  /// With [isShown] the run is the one the Factory follows; a rerun that looks
  /// for who broke a check is not.
  Future<bool> _passesOn(
    TrainCheck check,
    String folder, {
    bool isShown = false,
  }) async {
    final List<String>? trees = await _treesReadBy(check, folder);
    final String? inputs = trees == null ? null : _passKey(check, trees);
    // Unlike `inputs`, the same for a whole check and a run of a few of its
    // files.
    final String? code = trees != null && check.kind.runsTestFiles
        ? [check.kind.key, check.folder, ...trees].join(' ')
        : null;
    if (inputs != null &&
        _recentPasses().any((pass) => pass['inputs'] == inputs)) {
      // It may have failed earlier on this train and passed since.
      if (isShown) progress.notePassed(check);
      return true;
    }
    final bool isPassing = await _timed(check.label, () async {
      final String? progressFile = isShown ? progress.start(check) : null;
      final earlierRuns = <FailedBeforeRerun>[];
      Future<FailedRun?> run() => runCheck(
        check,
        folder,
        progressFile: progressFile,
        onFailedBeforeRerun: earlierRuns.add,
      );
      FailedRun? failed = await run();
      if (failed != null && failed.isOnlyOverload) {
        failedChecks.noteRanAgain(failedChecks.keep(check, failed, _aboard));
        await _untilMacEases(check);
        failed = await run();
      }
      if (isShown) progress.end(check, passed: failed == null);
      for (final earlier in earlierRuns) {
        _noteFailedBeforeRerun(check, earlier);
      }
      if (failed == null) {
        if (code != null) flakyTests.notePass(code, check);
        return true;
      }
      final KeptFailure kept = failedChecks.keep(check, failed, _aboard);
      if (failed.isOnlyOverload &&
          _putOffSoFar(inputs ?? check.label) < _trainsPutOffAtMost) {
        _putOff.append([
          {
            'inputs': inputs ?? check.label,
            'at': DateTime.now().millisecondsSinceEpoch,
          },
        ]);
        throw _NoVerdict(check);
      }
      _lastFailure[check.wholeKey] = kept;
      _log('Failed: ${check.label}\n${kept.report}');
      // What may be the overload's doing is no sign of a flaky test.
      final List<CheckFailure> telling = [
        for (final failure in failed.failures)
          if (!failed.isOnOverloadedMac || failure.showsLeakedState) failure,
      ];
      if (code != null && (!failed.isOnOverloadedMac || telling.isNotEmpty)) {
        flakyTests.noteFailure(
          code,
          label: check.label,
          failures: telling,
          kept: kept,
        );
      }
      return false;
    });
    if (isPassing) _rememberPass(inputs);
    return isPassing;
  }

  /// How many trains in the past day ran out of time on these [inputs] on an
  /// overloaded Mac and judged nobody.
  int _putOffSoFar(String inputs) => _putOff.read().where((putOff) {
    return putOff['inputs'] == inputs &&
        DateTime.now().millisecondsSinceEpoch - (putOff['at'] as int) <
            const Duration(days: 1).inMilliseconds;
  }).length;

  /// Waits for the Mac to stop being overloaded, for 15 minutes at most.
  Future<void> _untilMacEases(TrainCheck check) async {
    _log(
      'Waiting: ${check.label} ran out of time on an overloaded Mac, so it '
      'runs again once the Mac eases.',
    );
    final DateTime givenUpAt = DateTime.now().add(const Duration(minutes: 15));
    while (macLoad().isOverloaded && DateTime.now().isBefore(givenUpAt)) {
      await Future<void>.delayed(easeCheckEvery);
    }
  }

  /// Keeps what failed as any failed run is, and queues what of it is flaky.
  void _noteFailedBeforeRerun(TrainCheck check, FailedBeforeRerun earlier) {
    final KeptFailure kept = failedChecks.keep(
      check,
      FailedRun(failures: earlier.failures, output: earlier.output),
      _aboard,
    );
    if (earlier.bundledFiles.isEmpty && earlier.otherFiles.isEmpty) {
      failedChecks.noteRanAgain(kept);
    } else {
      failedChecks.notePassedAlone(kept);
    }
    _log('Failed before a rerun: ${check.label}\n${kept.report}');
    flakyTests.notePassedAlone(check, earlier, kept: kept);
  }

  Future<List<TrainCheck>> _withoutRecentPass(
    List<TrainCheck> checks,
    String folder,
  ) async {
    final Set<Object?> passed = {
      for (final pass in _recentPasses()) pass['inputs'],
    };
    return [
      for (final check in checks)
        if (!passed.contains(await inputsOf(check, folder))) check,
    ];
  }

  /// All that is queued, or an urgent rider alone, so that no other's checks or
  /// conflicts slow it. While main is broken all go, as a fix may be among them.
  Future<List<QueuedRider>> _nextRiders() async {
    final List<QueuedRider> queued = _queued();
    if (await _brokenMain() != null) return queued;
    final Set<String> urgent = {
      for (final id in await urgentFeedbackIds()) id.substring(0, 8),
    };
    final QueuedRider? alone = queued.firstWhereOrNull(
      (rider) =>
          rider.waitingFor == null &&
          copies.sharersOf(rider.name).any(urgent.contains),
    );
    return alone == null ? queued : [alone];
  }

  /// Takes what is queued now to main, dropping what cannot go.
  Future<void> _runOnce() async {
    for (;;) {
      final String? reason = await holdReason();
      if (reason == null) break;
      _log('Waiting: $reason');
      await Future<void>.delayed(const Duration(seconds: 30));
    }
    // Under the lock, so nothing is appending while the expired ones are
    // dropped.
    _passes.write(_recentPasses());
    final List<QueuedRider> riders = await _nextRiders();
    _log('Shipping ${riders.map((rider) => rider.name).join(', ')}');
    final String startedAt = DateTime.now().toUtc().toIso8601String();
    // Filled as the train queues them, and written once it is over.
    _queuedJobIds.clear();
    try {
      await _timed(
        'train of ${riders.length}',
        () => _carry(riders, startedAt),
        noted: {
          'items': [
            for (final rider in riders) ...copies.sharersOf(rider.name),
          ],
          'deploys': _queuedJobIds,
        },
      );
    } on _NoVerdict catch (noVerdict) {
      _log(
        'Not judged: ${noVerdict.check.label} ran out of time on an overloaded '
        'Mac twice, so what is queued stays for the next train.',
      );
    } finally {
      // After the riders have their answers, so that filing holds none of them
      // up.
      await flakyTests.fileWaiting();
      queue.noteOver();
    }
  }

  List<String> _changedFiles(Iterable<_Stacked> stacked) => [
    for (final each in stacked)
      for (final (:range, :files) in each.ranges)
        for (final file in files) path.join(range.repo, file),
  ];

  /// [riders] without those a campaign's limits hold back, which are told why.
  Future<List<QueuedRider>> _withinCampaignLimits(
    List<QueuedRider> riders,
  ) async {
    final Future<String?> Function(QueuedRider rider)? refusalOf =
        campaignRefusal;
    if (refusalOf == null) return riders;
    final List<QueuedRider> within = [];
    for (final rider in riders) {
      final String? refusal = await _timed(
        'campaign limits',
        () => refusalOf(rider),
      );
      if (refusal == null) {
        within.add(rider);
        continue;
      }
      _sendBack(rider, refusal, cause: 'Over a campaign limit');
    }
    return within;
  }

  Future<void> _carry(List<QueuedRider> queued, String startedAt) async {
    var riders = await _withinCampaignLimits(queued);
    if (riders.isEmpty) return;
    _passedOnRerun.clear();
    for (;;) {
      // Noted before stacking, so that its riders read as boarding rather than
      // as still waiting. No checks yet: that is how boarding is told apart.
      queue.noteRunning(
        RunningTrain(
          pid: pid,
          startedAt: startedAt,
          riders: [for (final rider in riders) rider.queuing],
          checks: null,
          packagesAtOnce: null,
        ),
      );
      final _Train train = await _timed('stack', () => _stack(riders));
      riders = [for (final each in train.stacked) each.rider];
      if (riders.isEmpty) return;
      _aboard = [for (final rider in riders) rider.name];
      final AffectedChecks affected = await _affectedBy(train);
      final List<TrainCheck> checks = affected.checks;
      final List<TrainCheck> toRun = await _withoutRecentPass(
        checks,
        train.folder,
      );
      progress.clear();
      final List<TrainCheck> checksWithFiles = [
        for (final check in toRun)
          check.withFiles(
            AffectedChecks.testFilesOf(
              check,
              path.join(train.folder, check.folder),
            ),
          ),
      ];
      final _Failure? failure = await _failureOf(
        train,
        checks,
        noteRunning: (packagesAtOnce) => queue.noteRunning(
          RunningTrain(
            pid: pid,
            startedAt: startedAt,
            riders: [for (final rider in riders) rider.queuing],
            checks: checksWithFiles,
            packagesAtOnce: packagesAtOnce,
          ),
        ),
      );
      if (failure != null) {
        final QueuedRider? rider = failure.rider;
        if (rider == null) {
          return _sendToFixMain(riders, train.behind, failure.check);
        }
        _sendBack(
          rider,
          '${failure.check.label} fails with your commits and passes without them. '
          'Run it in your copy after `git rebase` onto main, fix, commit and ship again.\n'
          '${_lastFailure[failure.check.wholeKey]!.report}',
          cause: failure.check.failureCaption,
        );
        riders = [
          for (final each in riders)
            if (each != rider) each,
        ];
        continue;
      }
      if (await _timed(
        'land and queue deploys',
        () => _land(train, affected),
      )) {
        return;
      }
      _log(
        'main or its pending edits moved while the checks ran. Stacking and checking again.',
      );
    }
  }

  /// What to run on the stack. Resolves the dependencies of the apps whose
  /// lock files may change, to see which packages the change brings them.
  Future<AffectedChecks> _affectedBy(_Train train) async {
    final List<String> changed = _changedFiles(train.stacked);
    final Set<String> unresolved = {};
    for (final app in AffectedChecks.of(train.folder, changed).appsToResolve) {
      final bool isResolved = await _timed(
        'flutter pub get in $app',
        () => resolveDependencies(path.join(train.folder, app)),
      );
      if (!isResolved) unresolved.add(app);
    }
    final Map<String, String> bases = {};
    for (final each in train.stacked) {
      for (final (:range, files: _) in each.ranges) {
        bases.putIfAbsent(range.repo, () => range.base);
      }
    }
    return AffectedChecks.of(
      train.folder,
      changed,
      asked: [for (final each in train.stacked) ...each.rider.apps],
      before: BeforeChange(
        textOf: _textsAt(train.folder, bases),
        unresolvedApps: unresolved,
      ),
    );
  }

  /// Reads a file under [folder] as its repo had it at the commit [bases] names
  /// for it, or at its head where the repo takes no commits.
  String? Function(String file) _textsAt(
    String folder,
    Map<String, String> bases,
  ) {
    final List<String> repos = copies.repos();
    return (file) {
      final String? repo = repos
          .where((each) => file.startsWith('$each/'))
          .firstOrNull;
      if (repo == null) return null;
      return GitCheckout(
        path.join(folder, repo),
      ).committedText(bases[repo] ?? 'HEAD', file.substring(repo.length + 1));
    };
  }

  Future<String> _freshStaging() => _freshCopyOfMain(FeedbackCopies.stagingId);

  /// A copy of the code, kept between trains, with [repo] at [revision] and
  /// the rest at main.
  Future<String> copyAt(String repo, String revision) async {
    final String folder = await _freshCopyOfMain(FeedbackCopies.beforeChangeId);
    await GitCheckout(path.join(folder, repo))
        .run(['checkout', '--quiet', '--detach', revision]);
    return folder;
  }

  /// The copy kept for [id] at each repo's main, keeping its build output warm.
  Future<String> _freshCopyOfMain(String id) async {
    final String folder = copies.folderOf(id);
    final List<String> repos = copies.repos();
    if (!repos.every(
      (repo) => File(path.join(folder, repo, '.git')).existsSync(),
    )) {
      return copies.make(id);
    }
    for (final repo in repos) {
      final git = GitCheckout(path.join(folder, repo));
      // Left under way if main changed the same lines while the last checks ran.
      try {
        await git.run(['rebase', '--abort']);
      } on GitFailure {
        // There was none.
      }
      await git.run(['reset', '--quiet', '--hard']);
      await git.run(['clean', '-fdq']);
      await git.run([
        'checkout',
        '--quiet',
        '--detach',
        await _headOf(path.join(copies.codeRoot, repo)),
      ]);
    }
    for (final stale in ['.landed_commits.json', '.landed_inputs.json']) {
      final file = File(path.join(folder, stale));
      if (file.existsSync()) file.deleteSync();
    }
    await copies.retakeSettingsAndRealData(folder);
    return folder;
  }

  /// Each rider's commits on top of main and of those queued before it. One
  /// that cannot go on now waits or goes back.
  Future<_Train> _stack(List<QueuedRider> riders) async {
    final String folder = await _freshStaging();
    final List<_Stacked> stacked = [];
    final List<QueuedRider> behind = [];
    for (final rider in riders) {
      _Picked picked;
      // One rider's broken copy must not stop every train after it.
      try {
        picked = await _pick(folder, rider);
      } on Exception catch (error) {
        picked = _Picked(error: '$error');
      }
      if (picked.stacked case final _Stacked onTrain) {
        stacked.add(onTrain);
      } else if (picked.unfinishedEdits != null) {
        _noteWait(rider, picked.unfinishedEdits);
      } else if (picked.conflictsIn != null &&
          stacked.isNotEmpty &&
          await _appliesToMain(rider)) {
        behind.add(rider);
        _noteWait(
          rider,
          'Waiting for ${stacked.map((ahead) => ahead.rider.name).join(', ')} to land or go back: '
          'it conflicts with them in ${picked.conflictsIn}, not with main.',
        );
      } else {
        _sendBack(
          rider,
          picked.error ??
              'It conflicts in ${picked.conflictsIn}. '
                  "In your copy, `git rebase` onto that repo's main, resolve, run your checks and ship again.",
          cause: picked.error == null
              ? 'Conflicts with main'
              : 'Its commits could not be stacked',
        );
      }
    }
    return _Train(folder: folder, stacked: stacked, behind: behind);
  }

  /// Cherry-picks the rider onto [folder], leaving it as it was when it cannot
  /// go on.
  Future<_Picked> _pick(String folder, QueuedRider rider) async {
    final String? edits = await _unfinishedEdits(rider);
    if (edits != null) return _Picked(unfinishedEdits: edits);
    final List<({CommitRange range, List<String> files})> ranges = [];
    for (final MapEntry(key: repo, value: commits) in rider.heads.entries) {
      final git = GitCheckout(path.join(folder, repo));
      final String before = await git.run(['rev-parse', 'HEAD']);
      try {
        await git.run([
          'cherry-pick',
          '--empty=drop',
          '${commits.base}..${commits.head}',
        ]);
      } on GitFailure {
        await git.run(['cherry-pick', '--abort']);
        for (final done in ranges) {
          await GitCheckout(path.join(folder, done.range.repo))
              .run(['reset', '--quiet', '--hard', done.range.base]);
        }
        await git.run(['reset', '--quiet', '--hard', before]);
        return _Picked(conflictsIn: repo);
      }
      await _foldInFormatting(git, since: before);
      ranges.add((
        range: CommitRange(
          repo: repo,
          base: before,
          head: await git.run(['rev-parse', 'HEAD']),
        ),
        files: await _filesBetween(repo, commits.base, commits.head),
      ));
    }
    return _Picked(
      stacked: _Stacked(rider: rider, ranges: ranges),
    );
  }

  /// Amends the last commit with the formatting of the Dart files changed
  /// [since], so that none lands unformatted: whoever formatted one next would
  /// count every re-wrapped line as their own work.
  Future<void> _foldInFormatting(
    GitCheckout git, {
    required String since,
  }) async {
    final List<String> dartFiles = await git.paths([
      'diff',
      '--name-only',
      '-z',
      '--diff-filter=d',
      since,
      'HEAD',
      '--',
      '*.dart',
    ]);
    if (dartFiles.isEmpty) return;
    await formatDartFiles(git.folder, dartFiles);
    if ((await git.run(['status', '--porcelain', '--untracked-files=no']))
        .isEmpty) {
      return;
    }
    await git.run([
      'commit',
      '--quiet',
      '--all',
      '--amend',
      '--no-edit',
      '--allow-empty',
    ]);
  }

  Future<List<String>> _filesBetween(String repo, String base, String head) =>
      GitCheckout(path.join(copies.codeRoot, repo))
          .paths(['diff', '--name-only', '-z', base, head]);

  /// What to wait for when `Active/` has unfinished edits to the rider's files,
  /// else null.
  Future<String?> _unfinishedEdits(QueuedRider rider) async {
    for (final MapEntry(key: repo, value: commits) in rider.heads.entries) {
      final List<String> files = await _filesBetween(
        repo,
        commits.base,
        commits.head,
      );
      final List<String> pending = await GitCheckout(
        path.join(copies.codeRoot, repo),
      ).pendingFiles();
      final List<String> inTheWay = [
        for (final file in pending)
          if (files.contains(file)) file,
      ];
      if (inTheWay.isNotEmpty) {
        return 'Waiting for the unfinished edits in $repo to be committed: ${inTheWay.join(', ')}.';
      }
    }
    return null;
  }

  /// Whether the rider conflicts with nothing that has landed.
  Future<bool> _appliesToMain(QueuedRider rider) async {
    for (final MapEntry(key: repo, value: commits) in rider.heads.entries) {
      try {
        await GitCheckout(path.join(copies.codeRoot, repo)).run([
          'merge-tree',
          '--write-tree',
          '--merge-base=${commits.base}',
          'HEAD',
          commits.head,
        ]);
      } on GitFailure {
        return false;
      }
    }
    return true;
  }

  /// Sends the first rider to fix main. The others are not yet tried: one of
  /// them may hold the fix, hidden in this train under a rider that fails the
  /// check too.
  Future<void> _sendToFixMain(
    List<QueuedRider> riders,
    List<QueuedRider> behind,
    TrainCheck check,
  ) async {
    final Map<String, dynamic>? broken = await _brokenMain();
    if (broken != null &&
        !riders.any((rider) => rider.name == broken['fixer'])) {
      // Those behind would only be stacked behind the same riders again.
      _brokenMainFile.writeAsStringSync(
        jsonEncode({
          ...broken,
          'tried': [
            for (final rider in [...riders, ...behind]) rider.queuing,
          ],
        }),
      );
      return;
    }
    final QueuedRider fixer = riders.first;
    _brokenMainFile.writeAsStringSync(
      jsonEncode({
        'label': check.label,
        'fixer': fixer.name,
        'mains': await _mains(),
        'at': DateTime.now().millisecondsSinceEpoch,
        'tried': <String>[],
      }),
    );
    _sendBack(
      fixer,
      '${check.label} fails on main itself, so nothing can ship until it passes. '
      'Fix it in your copy along with your work, commit and ship again. Whatever else is queued waits for you.\n'
      '${_lastFailure[check.wholeKey]!.report}',
      cause: '${check.failureCaption} on main',
    );
  }

  /// The first check in the list's order that the stack fails, or null. A
  /// package's own checks run one after another, and builds after all the rest.
  /// [noteRunning] is told how many packages are checked side by side, before
  /// any check starts.
  Future<TrainCheck?> _firstFailing(
    List<TrainCheck> checks,
    String folder, {
    required void Function(int packagesAtOnce) noteRunning,
  }) async {
    Future<bool> passes(TrainCheck check) =>
        _passesOn(check, folder, isShown: true);
    final Map<String, List<TrainCheck>> byPackage = {};
    for (final check in checks) {
      if (!check.kind.isBuild) {
        byPackage.putIfAbsent(check.folder, () => []).add(check);
      }
    }
    final List<List<TrainCheck>> waiting = byPackage.values.toList();
    final List<TrainCheck> failed = [];
    Future<void> work() async {
      while (failed.isEmpty && waiting.isNotEmpty) {
        for (final check in waiting.removeAt(0)) {
          if (!await passes(check)) {
            failed.add(check);
            break;
          }
        }
      }
    }

    final int lanes = macLoad().packagesAtOnce;
    noteRunning(lanes);
    // All are waited for, so that none still runs while the staging copy is
    // reset.
    await Future.wait([for (var lane = 0; lane < lanes; lane++) work()]);
    if (failed.isNotEmpty) {
      failed.sort(
        (left, right) => checks.indexOf(left).compareTo(checks.indexOf(right)),
      );
      return failed.first;
    }
    for (final check in checks.where((check) => check.kind.isBuild)) {
      if (!await passes(check)) return check;
    }
    return null;
  }

  /// The first check the stack fails, with the rider that breaks it, or with
  /// none when no rider does and main fails it alone. Null when all pass.
  Future<_Failure?> _failureOf(
    _Train train,
    List<TrainCheck> checks, {
    required void Function(int packagesAtOnce) noteRunning,
  }) async {
    final List<QueuedRider> riders = [
      for (final each in train.stacked) each.rider,
    ];
    for (;;) {
      final TrainCheck? check = await _firstFailing(
        checks,
        train.folder,
        noteRunning: noteRunning,
      );
      if (check == null) return null;
      final (QueuedRider? rider, bool isPassing) = await _addOneByOne(
        check,
        riders,
      );
      if (rider != null) return _Failure(check: check, rider: rider);
      if (!isPassing) return _Failure(check: check);
      final KeptFailure kept = _lastFailure[check.wholeKey]!;
      failedChecks.notePassedOnRerun(kept);
      _passedOnRerun.add('${check.label}\n${kept.report}');
      // It passed this time with every rider on. Picked anew, under new commit
      // ids.
      train.stacked = (await _stack(riders)).stacked;
    }
  }

  /// Stacks the riders on main one at a time, up to the one that turns [check]
  /// from passing to failing, running only the test files that failed. When
  /// they pass with every rider on, the whole check has: the rest of it passed
  /// before.
  Future<(QueuedRider?, bool)> _addOneByOne(
    TrainCheck check,
    List<QueuedRider> riders,
  ) async {
    final List<String> files = _lastFailure[check.wholeKey]!.failedFiles;
    final TrainCheck retried = check.onlyFiles(files);
    final String folder = await _freshStaging();
    var isPassing = await _passesOn(retried, folder);
    for (final rider in riders) {
      await _pick(folder, rider);
      final bool passesWithIt = await _passesOn(retried, folder);
      if (isPassing && !passesWithIt) return (rider, false);
      isPassing = passesWithIt;
    }
    if (isPassing && files.isNotEmpty) {
      _rememberPass(await inputsOf(check, folder));
    }
    return (null, isPassing);
  }

  /// False when main moved, so that the riders must be stacked and checked
  /// again.
  Future<bool> _land(_Train train, AffectedChecks affected) async {
    final String folder = train.folder;
    // What a check wrote is not part of what ships.
    for (final repo in copies.repos()) {
      final git = GitCheckout(path.join(folder, repo));
      await git.run(['checkout', '--quiet', '--', '.']);
      await git.run(['clean', '-fdq']);
    }
    var warning = '';
    // Written first, so that a train cut off once main has moved still owes it.
    for (final each in train.stacked) {
      for (final (:range, :files) in each.ranges) {
        owedLandings.noteLanding(each.rider.name, range, [
          for (final file in files) path.join(range.repo, file),
        ]);
      }
    }
    final List<String> changed = _changedFiles(train.stacked);
    final List<String> asked = [
      for (final each in train.stacked) ...each.rider.apps,
    ];
    // Before landing: the daemon must never see the change on main unheld.
    final String? owedRecord = owedServerSteps.record(
      files: changed,
      apps: [
        for (final app in AffectedChecks.of(folder, changed).apps) app.id,
        ...asked,
      ],
    );
    try {
      await copies.land(FeedbackCopies.stagingId, keepsBuildOutput: true);
    } on CannotLand catch (error) {
      if (owedRecord != null && !error.message.contains('was not pushed')) {
        owedServerSteps.forget(owedRecord);
      }
      if (RegExp(r'main (had moved on|has changed the same lines)')
          .hasMatch(error.message)) {
        return false;
      }
      // Edits made since stacking: stacking again leaves those riders waiting.
      for (final each in train.stacked) {
        if (await _unfinishedEdits(each.rider) != null) return false;
      }
      if (!error.message.contains('was not pushed')) {
        for (final each in train.stacked) {
          _sendBack(each.rider, error.message, cause: 'Could not be landed');
        }
        return true;
      }
      warning = ' ${error.message}';
    }
    if (_brokenMainFile.existsSync()) _brokenMainFile.deleteSync();
    owedFullSuites.noteLanding(
      partlyRun: affected.partlyRunSuites,
      wholeRun: {
        for (final check in affected.checks)
          if (check.kind == TrainCheckKind.test && check.files == null)
            check.folder,
      },
      riders: [for (final each in train.stacked) each.rider.name],
    );
    final inputsFile = File(path.join(folder, '.landed_inputs.json'));
    final Map<String, dynamic>? inputs = inputsFile.existsSync()
        ? jsonDecode(inputsFile.readAsStringSync()) as Map<String, dynamic>
        : null;
    // With what each landed before and was not finished, so that shipping it
    // again, when that has nothing new, answers as it did the first time.
    final Map<String, List<String>> owed = {
      for (final each in train.stacked)
        each.rider.name: await owedLandings.filesOnMain(
          each.rider.name,
          copies.codeRoot,
        ),
    };
    final Map<_Stacked, List<AffectedApp>> reached = {
      for (final each in train.stacked)
        each: AffectedChecks.of(
          folder,
          owed[each.rider.name]!,
        ).appsToInstall(folder, each.rider.apps),
    };
    final List<_QueuedDeploy> deploys = await _queueEachOnce(
      reached.values.expand((apps) => apps),
    );
    _queuedJobIds.addAll(_Shipment(deploys).jobIds);
    final String flaky = _passedOnRerun.isEmpty
        ? ''
        : '\nFailed on this train, then passed on rerun:\n${_passedOnRerun.join('\n')}';
    for (final each in train.stacked) {
      var unmoved = '';
      try {
        await _recordOn(each, inputs);
      } on Exception catch (error) {
        unmoved = ' Your copy could not be moved up to main: $error';
      }
      final String repos = each.ranges.isEmpty
          ? 'nothing new'
          : each.ranges.map((stacked) => stacked.range.repo).join(', ');
      final shipment = _Shipment([
        for (final deploy in deploys)
          if (reached[each]!.any((app) => app.id == deploy.appId)) deploy,
      ]);
      // What the factory has left to do for it: see lib/finishing.
      _answer(
        each.rider,
        TrainOutcome(
          isLanded: true,
          message: 'On main: $repos. ${shipment.said}$warning$unmoved$flaky',
          files: owed[each.rider.name]!,
          jobIds: shipment.jobIds,
          notQueued: shipment.notQueued,
          afterAnyWorkout: shipment.afterAnyWorkout,
        ),
      );
    }
    return true;
  }

  /// What Feedback reads about the landing, and the rider's copy moved up to
  /// main.
  Future<void> _recordOn(_Stacked landed, Map<String, dynamic>? inputs) async {
    final String folder = path.join(copies.root, landed.rider.name);
    final List<String> own = _changedFiles([landed]);
    final inputsFile = File(path.join(folder, '.landed_inputs.json'));
    if (inputsFile.existsSync()) inputsFile.deleteSync();
    if (inputs != null) {
      inputsFile.writeAsStringSync(
        jsonEncode({
          for (final file in own)
            if (inputs.containsKey(file)) file: inputs[file],
        }),
      );
    }
    for (final (:range, files: _) in landed.ranges) {
      await copies.recordLanded(folder, range);
      // Only what was queued is replaced; anything committed since stays on
      // top.
      await GitCheckout(path.join(folder, range.repo)).run([
        'rebase',
        '--quiet',
        '--autostash',
        '--onto',
        await _headOf(path.join(copies.codeRoot, range.repo)),
        landed.rider.heads[range.repo]!.head,
      ]);
      // What it kept safe is on main now.
      try {
        await GitCheckout(path.join(copies.codeRoot, range.repo)).run([
          'branch',
          '-D',
          FeedbackCopies.handOverBranchOf(landed.rider.name),
        ]);
      } on GitFailure {
        // It was not handed over.
      }
    }
    await copies.deleteBuildOutput(folder);
  }

  /// Riders that reach the same app share its one job.
  Future<List<_QueuedDeploy>> _queueEachOnce(Iterable<AffectedApp> apps) async {
    final List<_QueuedDeploy> queued = [];
    for (final app in {for (final app in apps) app.id: app}.values) {
      for (final platform in app.platforms) {
        final target = _QueuedDeploy(appId: app.id, platform: platform);
        if (target.waitsForAnyWorkout) {
          queued.add(target);
          continue;
        }
        try {
          queued.add(
            _QueuedDeploy(
              appId: app.id,
              platform: platform,
              jobId: await deploy(app.id, platform),
            ),
          );
        } on Exception catch (error) {
          queued.add(
            _QueuedDeploy(appId: app.id, platform: platform, failure: '$error'),
          );
        }
      }
    }
    return queued;
  }

  /// Runs whole, on main as committed, each suite that landings ran only part
  /// of, and files what fails. Holds no train: it has a copy of its own. Does
  /// nothing while a train has riders on the way or another of these runs.
  Future<void> runOwedFullSuites() async {
    if (owedFullSuites.read().isEmpty) return;
    final ExclusiveFileLock? lock = ExclusiveFileLock.tryTake(
      path.join(queue.folder, 'full_suite_lock'),
    );
    if (lock == null) return;
    try {
      for (var owed in owedFullSuites.read()) {
        if (owed.unfiledFailure == null) {
          if (queue.riders().any((rider) => rider.waitingFor == null) ||
              await holdReason() != null) {
            return;
          }
          final String? report = await _failureOfWholeSuite(owed);
          if (report == null) {
            owedFullSuites.settle(owed);
            continue;
          }
          owed = owed.failedWith(report);
          owedFullSuites.keep(owed);
        }
        await fileFailedSuite(
          heading: owed.failureHeading,
          app: owed.app,
          message: owed.unfiledFailure!,
        );
        owedFullSuites.settle(owed);
      }
    } on _NoVerdict catch (noVerdict) {
      _log(
        'Not judged: ${noVerdict.check.label} ran out of time on an overloaded '
        'Mac twice, so the whole suite stays owed.',
      );
    } finally {
      await flakyTests.fileWaiting();
      await lock.release();
    }
  }

  /// What [owed] fails with twice over, or null. A failure that passes on rerun
  /// is noted as flaky.
  Future<String?> _failureOfWholeSuite(OwedFullSuite owed) async {
    final String folder = await _freshCopyOfMain(FeedbackCopies.fullSuiteId);
    _aboard = owed.riders;
    if (await _passesOn(owed.check, folder)) return null;
    final KeptFailure first = _lastFailure[owed.check.wholeKey]!;
    if (await _passesOn(owed.check.onlyFiles(first.failedFiles), folder)) {
      failedChecks.notePassedOnRerun(first);
      return null;
    }
    return _lastFailure[owed.check.wholeKey]!.report;
  }
}
