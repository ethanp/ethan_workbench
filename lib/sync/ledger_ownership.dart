import 'dart:io';

/// The one process allowed to open the deploy ledger file.
///
/// Two processes with the ledger open each write its tables and sync oplog.
/// SQLite then leaves an index that disagrees with its table (a second
/// `workbench:macos` row beside the first, and every deploy afterwards crashing
/// with "database disk image is malformed"). The daemon and the Mac app each
/// check that the other is not serving before opening it, but a check can race
/// and a stopping process can outlive its replacement. The operating system
/// refuses a second exclusive lock on the same file, and drops a lock when its
/// process dies, so a crash never leaves the ledger claimed.
class LedgerOwnership(final RandomAccessFile _lockedFile) {
  /// Claims [databasePath] for this process, or returns null when another
  /// process holds it.
  static Future<LedgerOwnership?> claim(String databasePath) async {
    final ownerFile = File('$databasePath.owner');
    // The lock is taken before the database creates its folder.
    await ownerFile.parent.create(recursive: true);
    final RandomAccessFile lockFile = await ownerFile.open(
      mode: FileMode.write,
    );
    try {
      await lockFile.lock(FileLock.exclusive);
    } on FileSystemException {
      await lockFile.close();
      return null;
    }
    return LedgerOwnership(lockFile);
  }

  /// Lets another process claim the ledger. Call after the database is closed.
  Future<void> release() async {
    await _lockedFile.unlock();
    await _lockedFile.close();
  }
}
