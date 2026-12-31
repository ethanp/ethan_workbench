import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as path;

import '../checks/test_run_log.dart';
import '../release_train/release_train_state.dart';
import 'factory_control.dart';
import 'factory_hold.dart';
import 'factory_report.dart';
import 'factory_timeline_reader.dart';
import 'factory_timeline_record.dart';
import 'release_train.dart';
import 'test_run_slot.dart';

/// The factory as the daemon reads and stops it.
class const FactoryCommand(
  final String workbenchRoot, {

  /// The feedback service's answer to `GET /bay-stints?since=`.
  required final Future<Map<String, dynamic>> Function(DateTime since)
  fetchBayStints,
}) {
  FactoryControl get _control =>
      FactoryControl(workbenchRoot, FactoryHold.onThisMac());

  /// Why no new work may start, or null.
  Future<String?> reasonNotToStart() => FactoryHold.onThisMac().reason();

  /// Throws when the feedback service does not answer.
  Future<FactoryTimelineRecord> timeline() => FactoryTimelineReader(
    path.dirname(path.dirname(workbenchRoot)),
    fetchBayStints: fetchBayStints,
    testRunLog: TestRunLog.onThisMac(),
  ).read(DateTime.now());

  Future<FactoryReport> report() async =>
      FactoryReport.fromJson(await rawReport());

  Future<Map<String, dynamic>> rawReport() async {
    final (status, releaseTrain) = await (
      _control.status(),
      rawReleaseTrain(),
    ).wait;
    return {...status, 'releaseTrain': releaseTrain};
  }

  /// Read on another isolate: it reads every kept test time.
  Future<Map<String, dynamic>> rawReleaseTrain() {
    final String codeRoot = path.dirname(path.dirname(workbenchRoot));
    return Isolate.run(() => releaseTrainState(codeRoot));
  }

  Future<ReleaseTrain> releaseTrain() async =>
      ReleaseTrain.fromJson(await rawReleaseTrain());

  /// Adds the processor's load now to the history the report carries.
  Future<void> recordLoad() => _control.recordLoad();

  /// The sessions' test runs alone, far cheaper than a whole [report].
  Future<List<TestRun>> testRuns() async =>
      TestRunSlots(FactoryHold.onThisMac().folder)
          .underWay(path.dirname(path.dirname(workbenchRoot)));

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
