import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import '../feedback_service/feedback_service_client.dart';
import '../finishing/finishing_steps.dart';
import '../finishing/mac_finishing_steps.dart';
import '../finishing/shipped_change.dart';
import '../finishing/shipped_change_finisher.dart';
import '../release_train/owed_server_steps.dart';
import 'workbench_daemon_client.dart';
import 'workbench_package.dart';

/// `workbench finish`: takes every shipped change nothing else is finishing
/// the rest of the way. The feedback session launcher runs it on each arrival.
class const FinishCommands({
  required final WorkbenchPackage workbenchPackage,
  required final void Function(String line) writeLine,

  /// Where `FEEDBACK_URLS` and `FEEDBACK_PASSWORD` are read.
  required final Map<String, String> environment,
  required final http.Client httpClient,

  /// Stands in for [MacFinishingSteps] in tests.
  final FinishingSteps Function(void Function(String line) log)? stepsFor,
}) {
  Future<void> finishShippedChanges() async {
    try {
      final feedbackService = FeedbackServiceClient.fromEnvironment(
        environment,
        httpClient,
      );
      // At once, so that the copies waiting together share one release train.
      await Future.wait([
        for (final copyName in (await _readyByCopy(feedbackService)).keys)
          _finishUnlessTaken(copyName, feedbackService),
      ]);
    } on FeedbackServiceFailure catch (failure) {
      throw CommandFailure(failure.message);
    }
  }

  /// The shipped changes of each copy of the code. A copy a session still
  /// holds a bay in is left for later: the train takes a copy whole, and would
  /// refuse it for what that session has yet to commit.
  Future<Map<String, List<ShippedChange>>> _readyByCopy(
    FeedbackServiceClient feedbackService,
  ) async {
    final served =
        ((await feedbackService.get('/feedback?status=all'))['feedback']
                as List<dynamic>)
            .cast<Map<String, dynamic>>();

    String copyOf(Map<String, dynamic> item) {
      final String id = item['id'] as String;
      final link = Link(
        path.join(
          workbenchPackage.root.parent.parent.path,
          '.feedback_copies',
          id.substring(0, 8),
        ),
      );
      return link.existsSync() ? path.basename(link.targetSync()) : id;
    }

    final Set<String> copiesAtWork = {
      for (final item in served)
        // A session has its work there also while it waits for the user or for a
        // bay, or was stopped for an urgent item.
        if (item['hasSessionUnderWay'] == true ||
            // All that a service from before the above says.
            item['holdsBay'] == true ||
            item['bumpedSession'] != null)
          copyOf(item),
    };
    final Map<String, List<ShippedChange>> byCopy = {};
    for (final item in served) {
      final ShippedChange? change = ShippedChange.fromFeedback(item);
      if (change == null) continue;
      final String copyName = copyOf(item);
      if (copiesAtWork.contains(copyName)) continue;
      byCopy.putIfAbsent(copyName, () => []).add(change);
    }
    return byCopy;
  }

  /// One finisher to a copy, held by a lock the kernel drops with it. It reads
  /// what to finish only once it holds the lock: whoever held it before may
  /// have resolved what an earlier list still shows as shipped.
  Future<void> _finishUnlessTaken(
    String copyName,
    FeedbackServiceClient feedbackService,
  ) async {
    final lockFile = File(
      path.join(
        workbenchPackage.logDirectory.path,
        'finishing',
        '$copyName.lock',
      ),
    )..createSync(recursive: true);
    final RandomAccessFile lock = lockFile.openSync(mode: FileMode.append);
    try {
      lock.lockSync();
    } on FileSystemException {
      lock.closeSync();
      return;
    }
    void log(String line) => writeLine('$copyName $line');
    final finisher = ShippedChangeFinisher(
      steps:
          stepsFor?.call(log) ??
          MacFinishingSteps(
            codeRoot: workbenchPackage.root.parent.parent.path,
            feedbackService: feedbackService,
            log: log,
          ),
      owedServerSteps: OwedServerSteps(
        workbenchPackage.root.parent.parent.path,
      ),
      log: log,
    );
    try {
      final Set<String> takenIds = {};
      // Again until nothing is left: what was shipped while this ran found the
      // copy locked.
      while (true) {
        final List<ShippedChange> untaken =
            [
                for (final change
                    in (await _readyByCopy(feedbackService))[copyName] ??
                        const <ShippedChange>[])
                  if (!takenIds.contains(change.feedbackId)) change,
              ]
              // Recorded landings first. A finisher cut off while recording one
              // leaves the rest to land again, which then owes nothing twice.
              ..sort(
                (left, right) => (left.landed == null ? 1 : 0).compareTo(
                  right.landed == null ? 1 : 0,
                ),
              );
        if (untaken.isEmpty) return;
        // What one train landed is finished apart from what another did, and
        // from what was shipped since.
        String trainOf(ShippedChange change) =>
            jsonEncode(change.landed?.toJson());
        final List<ShippedChange> fromOneTrain = [
          for (final change in untaken)
            if (trainOf(change) == trainOf(untaken.first)) change,
        ];
        takenIds.addAll(fromOneTrain.map((change) => change.feedbackId));
        await finisher.finish(fromOneTrain);
      }
    } finally {
      lock.closeSync();
    }
  }
}
