import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import '../finishing/feedback_service_client.dart';
import '../finishing/finishing_steps.dart';
import '../finishing/mac_finishing_steps.dart';
import '../finishing/shipped_change.dart';
import '../finishing/shipped_change_finisher.dart';
import 'workbench_daemon_client.dart';
import 'workbench_package.dart';

/// `workbench finish`: takes every shipped change nothing else is finishing
/// the rest of the way. The feedback session launcher runs it on each arrival.
class const FinishCommands({
  required final WorkbenchPackage workbenchPackage,
  required final void Function(String line) writeLine,
}) {
  Future<void> finishShippedChanges() async {
    final String? urls = Platform.environment['FEEDBACK_URLS'];
    final String? password = Platform.environment['FEEDBACK_PASSWORD'];
    if (urls == null || password == null) {
      throw const CommandFailure(
        'Set FEEDBACK_URLS and FEEDBACK_PASSWORD, as feedback-env.sh does.',
      );
    }
    final httpClient = http.Client();
    final feedbackService = FeedbackServiceClient(
      urls: urls.trim().split(RegExp(r'\s+')),
      password: password,
      httpClient: httpClient,
    );
    try {
      final served = await feedbackService.get('/feedback?status=all');
      // At once, so that the copies waiting together share one release train.
      await Future.wait([
        for (final MapEntry(key: copyName, value: changes) in _readyByCopy(
          (served['feedback'] as List<dynamic>).cast<Map<String, dynamic>>(),
        ).entries)
          _finishUnlessTaken(copyName, changes, feedbackService),
      ]);
    } on FinishingFailure catch (failure) {
      throw CommandFailure(failure.message);
    } finally {
      httpClient.close();
    }
  }

  /// The shipped changes of each copy of the code. A copy a session still
  /// holds a bay in is left for later: the train takes a copy whole, and would
  /// refuse it for what that session has yet to commit.
  Map<String, List<ShippedChange>> _readyByCopy(
    List<Map<String, dynamic>> served,
  ) {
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
        if (item['holdsBay'] == true) copyOf(item),
    };
    final Map<String, List<ShippedChange>> byCopy = {};
    for (final item in served) {
      final ShippedChange? change = ShippedChange.fromFeedback(item);
      if (change == null) continue;
      final String copyName = copyOf(item);
      if (copiesAtWork.contains(copyName)) continue;
      // What landed before is finished apart from what was shipped since.
      final String batch = change.landed == null ? copyName : '$copyName landed';
      byCopy.putIfAbsent(batch, () => []).add(change);
    }
    return byCopy;
  }

  /// One finisher to a copy, held by a lock the kernel drops with it.
  Future<void> _finishUnlessTaken(
    String copyName,
    List<ShippedChange> changes,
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
    try {
      await ShippedChangeFinisher(
        steps: MacFinishingSteps(
          codeRoot: workbenchPackage.root.parent.parent.path,
          feedbackService: feedbackService,
          log: log,
        ),
        log: log,
      ).finish(changes);
    } finally {
      lock.closeSync();
    }
  }
}
