import 'dart:io';

import '../release_train/exclusive_file_lock.dart';
import '../release_train/feedback_copies.dart';
import 'session_starter.dart';
import 'unreported_starts.dart';

/// One pass over all that can start now.
class SessionPass({
  required final SessionStarter starter,
  required final UnreportedStarts unreportedStarts,
  required final FeedbackCopies copies,

  /// The file locked while a pass runs.
  required final String lockFile,
}) {
  /// Its copy stays this long after it resolved its feedback, while it winds up.
  static const _windsUpWithin = Duration(minutes: 10);

  /// Two passes at once would both read an item as waiting and each start a
  /// session for it, so this waits for any other. The kernel drops the lock with
  /// the process, so a pass that crashed leaves nothing behind.
  Future<void> run() async {
    final RandomAccessFile lock = File(lockFile)
        .openSync(mode: FileMode.append);
    try {
      try {
        await lock.lock(FileLock.exclusive);
      } on FileSystemException {
        starter.log('${_now()} waiting for another pass to end');
        await lock.lock(FileLock.blockingExclusive);
      }
      await _startAll();
    } finally {
      await lock.close();
    }
  }

  String _now() => DateTime.now().toUtc().toIso8601String();

  Future<void> _startAll() async {
    // The service heard of these after all, though its answer was lost.
    unreportedStarts.forget([
      for (final item in await starter.feedbackWith('all'))
        if (item.claudeSession != null) item.id,
    ]);
    // Ahead of the starts, so that one that fails does not keep them running.
    await starter.stopFinishedSessions();
    for (
      StartedWork? found = await starter.startNext();
      found != null;
      found = await starter.startNext()
    ) {
      starter.log('${_now()} ${found.logLine}');
      if (found.claudeSession != null) {
        unreportedStarts.forget([found.feedbackId]);
      }
    }
    await _pruneCopies();
  }

  /// Removes the copies of feedback that is done with.
  Future<void> _pruneCopies() async {
    // Before the list is read, so that a hand-over's item is on it.
    final ExclusiveFileLock handOverLock = await copies.takeHandOverLock();
    final List<String> removed;
    try {
      final DateTime now = DateTime.now();
      removed = await copies.prune([
        for (final item in await starter.feedbackWith('all'))
          if (!item.isResolved ||
              (item.resolvedAt != null &&
                  now.difference(item.resolvedAt!) < _windsUpWithin))
            item.id,
      ]);
    } finally {
      await handOverLock.release();
    }
    for (final name in removed) {
      starter.log('Removed $name');
    }
  }
}
