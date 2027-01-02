import 'dart:io';
import 'dart:isolate';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;

import '../checks/test_run_log.dart';
import '../checks/test_run_processes.dart';
import '../agents/agent_change_log.dart';
import '../agents/open_agent_sessions.dart';
import '../hand_over/held_checkout.dart';
import '../hand_over/held_checkout_reader.dart';
import '../power/mac_power_reading.dart';
import '../release_train/change_forecast_reader.dart';
import '../release_train/feedback_copies.dart';
import '../release_train/release_train_state.dart';
import 'factory_control.dart';
import 'factory_hold.dart';
import 'factory_report.dart';
import 'factory_timeline_reader.dart';
import 'factory_timeline_record.dart';
import 'release_train.dart';
import 'test_run_slot.dart';

const _log = ELogger('FactoryCommand');

/// The factory as the daemon reads and stops it.
class FactoryCommand(
  final String workbenchRoot, {

  /// The app of each open feedback item, by its id.
  required final Future<Map<String, String>> Function() fetchOpenItemApps,

  /// The feedback service's answer to `GET /bay-stints?since=`.
  required final Future<Map<String, dynamic>> Function(DateTime since)
  fetchBayStints,
  required final Future<List<InstallRun>> Function(DateTime since) listInstalls,

  /// When the first deploy on record began; null without any.
  required final Future<DateTime?> Function() readFirstInstall,
  final MacPowerReading Function()? readPower,
}) {
  FactoryControl get _control => readPower == null
      ? FactoryControl(workbenchRoot, FactoryHold.onThisMac())
      : FactoryControl(
          workbenchRoot,
          FactoryHold.onThisMac(),
          readPower: readPower!,
        );

  /// Why no new work may start, or null.
  Future<String?> reasonNotToStart() => FactoryHold.onThisMac().reason();

  /// Throws when the feedback service does not answer.
  Future<FactoryTimelineRecord> timeline({required DateTime since}) =>
      FactoryTimelineReader(
        path.dirname(path.dirname(workbenchRoot)),
        fetchBayStints: fetchBayStints,
        listInstalls: listInstalls,
        readFirstInstall: readFirstInstall,
        testRunLog: TestRunLog.onThisMac(),
      ).read(since: since, now: DateTime.now());

  Future<FactoryReport> report() async =>
      FactoryReport.fromJson(await rawReport());

  Future<Map<String, dynamic>> rawReport() async {
    final (status, releaseTrain, changeForecasts, testTempFiles) = await (
      _control.status(),
      rawReleaseTrain(),
      _changeForecasts(),
      const TestRunProcesses().readTempFiles(
        testTimesFolder: TestRunLog.onThisMac().folder.path,
      ),
    ).wait;
    return {
      ...status,
      'releaseTrain': releaseTrain,
      'changeForecasts': changeForecasts,
      'testTempFiles': testTempFiles.toJson(),
    };
  }

  /// Every open copy's git is asked, so one reading serves this long.
  static const _forecastsHoldFor = Duration(minutes: 2);
  List<Map<String, Object?>> _lastForecasts = const [];
  DateTime? _forecastsReadAt;
  Future<List<Map<String, Object?>>>? _forecastsUnderWay;

  /// The last reading, renewed behind it once it is old; only the first is
  /// waited for.
  Future<List<Map<String, Object?>>> _changeForecasts() async {
    final DateTime? readAt = _forecastsReadAt;
    if (readAt == null ||
        DateTime.now().difference(readAt) > _forecastsHoldFor) {
      _forecastsUnderWay ??= _readChangeForecasts().whenComplete(
        () => _forecastsUnderWay = null,
      );
      if (readAt == null) await _forecastsUnderWay;
    }
    return _lastForecasts;
  }

  Future<List<Map<String, Object?>>> _readChangeForecasts() async {
    try {
      final String codeRoot = path.dirname(path.dirname(workbenchRoot));
      final Map<String, String> appOfItem = await fetchOpenItemApps();
      _lastForecasts = await _forecastsFrom(codeRoot, appOfItem);
      _forecastsReadAt = DateTime.now();
    } on Exception catch (error) {
      // The report still stands, on usual times.
      _log.log('Could not forecast the open changes: $error');
    }
    return _lastForecasts;
  }

  /// Static, so that the isolate takes only these two along.
  static Future<List<Map<String, Object?>>> _forecastsFrom(
    String codeRoot,
    Map<String, String> appOfItem,
  ) => Isolate.run(
    () async => [
      for (final forecast in await ChangeForecastReader(
        codeRoot,
      ).read(appOfItem))
        forecast.toJson(),
    ],
  );

  /// Read on another isolate: it reads every kept test time.
  Future<Map<String, dynamic>> rawReleaseTrain() {
    final String codeRoot = path.dirname(path.dirname(workbenchRoot));
    return Isolate.run(() => releaseTrainState(codeRoot));
  }

  Future<ReleaseTrain> releaseTrain() async =>
      ReleaseTrain.fromJson(await rawReleaseTrain());

  /// Adds the Mac's vitals now to the history the report carries.
  Future<void> recordVitals() => _control.recordVitals();

  /// The sessions' test runs alone, far cheaper than a whole [report].
  Future<List<TestRun>> testRuns() async =>
      TestRunSlots(FactoryHold.onThisMac().folder)
          .underWay(path.dirname(path.dirname(workbenchRoot)));

  Future<List<HeldCheckout>> heldCheckouts() {
    final String claudeFolder = path.join(
      Platform.environment['HOME']!,
      '.claude',
    );
    return HeldCheckoutReader(
      FeedbackCopies(path.dirname(path.dirname(workbenchRoot))),
      openSessions: OpenAgentSessions(claudeFolder: claudeFolder),
      changeLog: AgentChangeLog(folder: path.join(claudeFolder, 'agent-work')),
    ).read();
  }

  /// Hands the files over as the user, by `workbench hand-over`: `scripts/workbench`
  /// runs it, with where the feedback service answers.
  Future<void> handOver(HeldCheckout checkout) async {
    final ProcessResult handOver = await Process.run(
      path.join(workbenchRoot, 'scripts', 'workbench'),
      [
        'hand-over',
        'Uncommitted edits in ${path.basename(checkout.repo)} that held the '
            'train',
        for (final file in checkout.files)
          path.join(
            path.dirname(path.dirname(workbenchRoot)),
            checkout.repo,
            file.file,
          ),
      ],
      // Without a session the hand-over is the user's, whoever wrote the files.
      environment: const {'CLAUDE_CODE_SESSION_ID': ''},
    );
    if (handOver.exitCode == 0) return;
    throw ProcessException(
      'workbench',
      const ['hand-over'],
      '${handOver.stderr}'.trim(),
      handOver.exitCode,
    );
  }

  Future<void> pause() => _control.pause();

  Future<void> resume() => _control.resume();

  /// Stops one owner, or every stoppable one without [ownerId]. Throws with
  /// what survived.
  Future<void> stop({String? ownerId}) async {
    final List<FactoryOwner> survivors = await _control.stop(ownerId);
    if (survivors.isEmpty) return;
    throw ProcessException(
      'factory',
      ['stop', ?ownerId],
      'Still running: '
          '${survivors.map((owner) => '${owner.name} (${owner.processCount})').join(', ')}',
      1,
    );
  }
}
