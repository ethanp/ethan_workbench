import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/factory/test_run_slot.dart';

import '../support/wait_until.dart';

void main() {
  late Directory activeRoot;
  late String folder;

  setUp(() async {
    activeRoot = await Directory.systemTemp.createTemp('factory_runs_');
    folder = path.join(activeRoot.path, 'factory');
  });
  tearDown(() => activeRoot.delete(recursive: true));

  TestRunSlots slots(int count) => TestRunSlots(
    folder,
    count: count,
    retry: const Duration(milliseconds: 10),
  );

  Future<TestRunSlot> take(
    TestRunSlots from, {
    bool isForTrain = false,
    String runFolder = '/none',
    String? sessionId,
  }) => from.take(
    isForTrain: isForTrain,
    runFolder: runFolder,
    sessionId: sessionId,
    log: (_) {},
  );

  Future<void> untilOneWaits() => until(
    () => slots(1).underWay(activeRoot.path).any((run) => run.isWaiting),
    what: 'a test run waits for a slot',
  );

  test('a test run waits while every slot is taken', () async {
    final TestRunSlot first = await take(slots(1));
    TestRunSlot? second;
    final Future<void> waiting = take(slots(1)).then((slot) => second = slot);
    await untilOneWaits();
    expect(second, isNull);
    await first.release();
    await waiting;
    await second!.release();
  });

  test('a session waits when only one run may work at once just now', () async {
    TestRunSlots oneAtOnce() => TestRunSlots(
      folder,
      atOnceNow: () => 1,
      retry: const Duration(milliseconds: 10),
    );
    final TestRunSlot first = await take(oneAtOnce());
    TestRunSlot? second;
    final Future<void> waiting = take(oneAtOnce())
        .then((slot) => second = slot);
    await untilOneWaits();
    expect(second, isNull);
    await first.release();
    await waiting;
    await second!.release();
  });

  test('the train never waits for a slot, and sessions get one fewer while it '
      'tests', () async {
    final List<TestRunSlot> trainRuns = await Future.wait([
      take(slots(2), isForTrain: true),
      take(slots(2), isForTrain: true),
    ]);
    final TestRunSlot first = await take(slots(2));
    TestRunSlot? second;
    final Future<void> waiting = take(slots(2)).then((slot) => second = slot);
    await untilOneWaits();
    expect(second, isNull);
    for (final trainRun in trainRuns) {
      await trainRun.release();
    }
    await waiting;
    await first.release();
    await second!.release();
  });

  test('each test run says whether it holds a slot or waits, and for which '
      'items', () async {
    final String copies = path.join(activeRoot.path, '.feedback_copies');
    Directory(path.join(copies, 'copy_aaaa1111')).createSync(recursive: true);
    Link(path.join(copies, 'aaaa1111')).createSync('copy_aaaa1111');
    final String inCopy = path.join(copies, 'copy_aaaa1111/Flutter/workbench');
    List<(List<String>, bool)> underWay() => [
      for (final run in slots(1).underWay(activeRoot.path))
        (run.feedbackIds, run.isWaiting),
    ]..sort((a, b) => a.$2 ? 1 : -1);

    final TestRunSlot held = await take(slots(1), runFolder: activeRoot.path);
    final Future<TestRunSlot> waiting = take(slots(1), runFolder: inCopy);
    await untilOneWaits();
    expect(underWay().toString(), '[([], false), ([aaaa1111], true)]');

    await held.release();
    final TestRunSlot next = await waiting;
    expect(underWay().toString(), '[([aaaa1111], false)]');
    await next.release();
    expect(underWay(), isEmpty);

    final TestRunSlot yours = await take(
      slots(1),
      runFolder: activeRoot.path,
      sessionId: 'mine',
    );
    expect(slots(1).underWay(activeRoot.path).single.sessionId, 'mine');
    await yours.release();

    // What a killed run leaves behind.
    final Process gone = await Process.start('/usr/bin/true', []);
    await gone.exitCode;
    File(path.join(folder, 'test-runs', 'left.json')).writeAsStringSync(
      jsonEncode({'pid': gone.pid, 'copy': null, 'isWaiting': false}),
    );
    expect(underWay(), isEmpty);
  });
}
