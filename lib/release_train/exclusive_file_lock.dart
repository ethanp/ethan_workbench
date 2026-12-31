import 'dart:async';
import 'dart:io';

/// A lock on a file that one holder has at a time, across processes and within
/// this one. The kernel drops it with a process, so a killed one never leaves it
/// taken.
class ExclusiveFileLock._(
  final RandomAccessFile _file,
  final Completer<void> _released,
) {
  /// The kernel's lock does not keep a process from itself, so those in one
  /// wait for each other here.
  static final Map<String, Future<void>> _lastHolderByFile = {};

  static Future<ExclusiveFileLock> take(String file) async {
    final Future<void> before = _lastHolderByFile[file] ?? Future.value();
    final released = Completer<void>();
    _lastHolderByFile[file] = released.future;
    await before;
    final RandomAccessFile opened = File(file).openSync(mode: FileMode.append);
    await opened.lock(FileLock.blockingExclusive);
    return ExclusiveFileLock._(opened, released);
  }

  Future<void> release() async {
    await _file.close();
    _released.complete();
  }
}
