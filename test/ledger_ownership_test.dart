import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/sync/ledger_ownership.dart';

/// A POSIX byte-range lock belongs to its process, so another process is the
/// only honest way to hold the ledger from the claimer's point of view.
const _holdLockThenSleep =
    'import fcntl, sys, time\n'
    'held = open(sys.argv[1], "w")\n'
    'fcntl.lockf(held, fcntl.LOCK_EX)\n'
    'print("held", flush=True)\n'
    'time.sleep(60)\n';

void main() {
  late Directory ledgerDirectory;
  late String ledgerPath;

  setUp(() {
    ledgerDirectory = Directory.systemTemp.createTempSync('ledger_ownership');
    ledgerPath = '${ledgerDirectory.path}/workbench_powersync.db';
  });

  tearDown(() => ledgerDirectory.deleteSync(recursive: true));

  test('a claim is refused while another process holds the ledger', () async {
    final Process otherProcess = await Process.start('python3', [
      '-c',
      _holdLockThenSleep,
      '$ledgerPath.owner',
    ]);
    addTearDown(otherProcess.kill);
    await otherProcess.stdout.transform(utf8.decoder).first;

    final LedgerOwnership? refusedOwner = await LedgerOwnership.claim(
      ledgerPath,
    );

    expect(refusedOwner, isNull);
  });

  test(
    'a claim succeeds once the process holding the ledger is gone',
    () async {
      final Process otherProcess = await Process.start('python3', [
        '-c',
        _holdLockThenSleep,
        '$ledgerPath.owner',
      ]);
      await otherProcess.stdout.transform(utf8.decoder).first;
      otherProcess.kill();
      await otherProcess.exitCode;

      final LedgerOwnership? owner = await LedgerOwnership.claim(ledgerPath);

      expect(owner, isNotNull);
      await owner!.release();
    },
  );
}
