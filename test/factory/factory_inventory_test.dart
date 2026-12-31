import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/factory/factory_hold.dart';
import 'package:workbench/factory/factory_inventory.dart';
import 'package:workbench/factory/factory_machine.dart';

MacProcess _running(
  int pid,
  int parentPid,
  String command, [
  double cpuPercent = 1,
]) => MacProcess(
  pid: pid,
  parentPid: parentPid,
  cpuPercent: cpuPercent,
  memoryKB: 1024,
  command: command,
);

void main() {
  final List<OwnedProcesses> owners = ownersOf(
    activeRoot: '/Active',
    services: const FactoryServices(loaded: ['daemon'], daemonPid: 30),
    appPid: 40,
    sessions: const [
      ClaudeProcess(
        pid: 10,
        isBackground: false,
        id: null,
        sessionId: 'mine',
        name: 'Mine',
      ),
      ClaudeProcess(
        pid: 20,
        isBackground: true,
        id: 'aaaa1111',
        sessionId: 'theirs',
        name: 'Feedback aaaa1111',
      ),
    ],
    processes: [
      _running(10, 1, 'claude'),
      _running(11, 10, '/bin/flutter_tester --x'),
      _running(20, 1, 'claude bg-spare'),
      _running(21, 20, '/bin/dartaotruntime frontend_server', 90),
      _running(30, 1, 'dartvm flutter_tools test daemon'),
      _running(31, 30, 'ruby deploy.rb books'),
      _running(32, 31, 'xcodebuild -workspace'),
      _running(40, 1, '/Applications/workbench.app/Contents/MacOS/workbench'),
      _running(
        50,
        1,
        '/bin/flutter_tester --packages=/Active/.feedback_copies/copy_bbbb2222/x',
      ),
      _running(51, 1, '/bin/flutter_tester --elsewhere'),
      _running(52, 1, '/Applications/Google Chrome.app/Contents/MacOS/Chrome'),
      _running(
        53,
        1,
        '/sdk/dartvm /Active/Flutter/workbench/builds/feedback_factory.dill '
        'question-hook',
      ),
    ],
    workingFolders: {51: '/Users/someone/other'},
  );
  List<int>? pidsOf(String id) => owners
      .where((owned) => owned.owner.id == id)
      .map((owned) => [...owned.pids]..sort())
      .firstOrNull;

  test("the factory's kernel file on the Dart VM is not a build tool", () {
    expect(owners.expand((owned) => owned.pids), isNot(contains(53)));
  });

  test('each process goes to the session or service whose tree it is in', () {
    expect(pidsOf('session:mine'), [10, 11]);
    expect(pidsOf('session:aaaa1111'), [20, 21]);
    expect(pidsOf('jobs'), [31, 32]);
    expect(pidsOf('service:daemon'), [30]);
    expect(pidsOf('service:app'), [40]);
  });

  test('a build tool left behind under Active/ is unowned, and names its '
      'feedback', () {
    expect(pidsOf('unowned:bbbb2222'), [50]);
    expect(
      owners.expand((owned) => owned.pids),
      isNot(anyOf(contains(51), contains(52))),
    );
  });

  test('only background sessions, daemon jobs and leftovers are stopped', () {
    expect(
      owners
          .where((owned) => owned.owner.isStoppable)
          .map((owned) => owned.owner.id),
      unorderedEquals(['jobs', 'session:aaaa1111', 'unowned:bbbb2222']),
    );
  });

  test('new work is held while paused or short of disk', () async {
    final hold = FactoryHold(
      (await Directory.systemTemp.createTemp('factory_hold_')).path,
    );
    addTearDown(() => Directory(hold.folder).delete(recursive: true));
    expect(await hold.reason(freeGB: 100), isNull);
    expect(await hold.reason(freeGB: 3), contains('3 GB'));
    hold.pauseFile.writeAsStringSync('now');
    expect(await hold.reason(freeGB: 100), contains('paused'));
  });
}
