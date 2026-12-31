import 'dart:async';
import 'dart:io';

/// A lock on a file, across processes and within this one. One holder has it at
/// a time, or any number that share it. The kernel drops it with a process, so
/// a killed one never leaves it taken.
///
/// The kernel's lock does not keep a process from itself, and closing any
/// handle on a file drops all of the process's locks on it, so what this
/// process holds is counted here and no held file is opened again.
class ExclusiveFileLock._(final String _file) {
  static final Map<String, _HeldFile> _heldFiles = {};
  static final Map<String, Future<void>> _lastWaiterByFile = {};

  RandomAccessFile get _held => _heldFiles[_file]!.opened;

  /// Waits for it.
  static Future<ExclusiveFileLock> take(String file) async {
    final Future<void> before = _lastWaiterByFile[file] ?? Future.value();
    final taken = Completer<void>();
    _lastWaiterByFile[file] = taken.future;
    await before;
    ExclusiveFileLock? lock;
    while ((lock = tryTake(file)) == null) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    taken.complete();
    return lock!;
  }

  /// Null when another holds it. [isShared] lets other sharers in, and keeps
  /// out whoever wants it alone.
  static ExclusiveFileLock? tryTake(String file, {bool isShared = false}) {
    final _HeldFile? held = _heldFiles[file];
    if (held != null) {
      if (!isShared || !held.isShared) return null;
      held.holders++;
      return ExclusiveFileLock._(file);
    }
    final RandomAccessFile opened = File(file).openSync(mode: FileMode.append);
    try {
      opened.lockSync(isShared ? FileLock.shared : FileLock.exclusive);
    } on FileSystemException {
      opened.closeSync();
      return null;
    }
    _heldFiles[file] = _HeldFile(opened, isShared: isShared);
    return ExclusiveFileLock._(file);
  }

  Future<void> release() async {
    final _HeldFile held = _heldFiles[_file]!;
    if (--held.holders > 0) return;
    _held.closeSync();
    _heldFiles.remove(_file);
  }
}

class _HeldFile(final RandomAccessFile opened, {required final bool isShared}) {
  int holders = 1;
}
