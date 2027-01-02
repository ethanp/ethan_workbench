import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import '../session_bays/session_bays.dart';
import '../power/mac_power_reading.dart';
import '../release_train/mac_load.dart';
import 'factory_hold.dart';
import 'factory_inventory.dart';
import 'factory_machine.dart';
import 'factory_report.dart';
import 'mac_memory.dart';
import 'machine_vitals_history.dart';
import 'test_run_slot.dart';

/// Lists and stops what the software factory runs on this Mac, for the daemon
/// and `scripts/factory`.
class const FactoryControl(
  final String workbenchRoot,
  final FactoryHold hold, {
  final FactoryMachine machine = const FactoryMachine(),

  /// The chip sample of whoever runs a sampler; only the daemon does.
  final MacPowerReading Function() readPower = _unsampledPower,
}) {
  static MacPowerReading _unsampledPower() => const MacPowerReading();

  String get activeRoot => path.dirname(path.dirname(workbenchRoot));

  MachineVitalsHistory get _vitalsHistory =>
      MachineVitalsHistory(File(path.join(hold.folder, 'vitals-history.json')));

  MachineReading _readingNow({
    required double load,
    required MacMemory memory,
    required double freeDiskGB,
    required MacPowerReading power,
  }) {
    double tenths(double amount) => (amount * 10).round() / 10;
    return MachineReading(
      at: DateTime.now(),
      load: tenths(load),
      memoryUsedGB: tenths(memory.usedGB),
      swapUsedGB: tenths(memory.swapUsedGB),
      freeDiskGB: tenths(freeDiskGB),
      chipWatts: power.packageWatts == null
          ? null
          : tenths(power.packageWatts!),
      thermalPressure: power.thermalPressure,
    );
  }

  /// Adds the Mac's vitals now to the history [status] carries.
  Future<void> recordVitals() async {
    final (load, memory, freeDiskGB) = await (
      machine.load(),
      machine.memory(),
      FactoryHold.freeDiskGB(),
    ).wait;
    _vitalsHistory.record(
      _readingNow(
        load: load,
        memory: memory,
        freeDiskGB: freeDiskGB,
        power: readPower(),
      ),
    );
  }

  File get _stoppedServices =>
      File(path.join(hold.folder, 'stopped-services.json'));

  Future<
    ({
      FactoryServices services,
      int? appPid,
      List<MacProcess> processes,
      List<OwnedProcesses> owners,
    })
  >
  _takeInventory() async {
    final (processes, sessions, services, appPid) = await (
      machine.processes(),
      machine.sessions(),
      machine.services(),
      machine.appPid(),
    ).wait;
    return (
      services: services,
      appPid: appPid,
      processes: processes,
      owners: ownersOf(
        processes: processes,
        sessions: sessions,
        services: services,
        appPid: appPid,
        workingFolders: await machine.workingFolders([
          for (final process in processes) process.pid,
        ]),
        activeRoot: activeRoot,
      ),
    );
  }

  /// What `factory status --json` prints.
  Future<Map<String, dynamic>> status({bool withDisk = false}) async {
    final (inventory, simulators, gpu, volume, holdReason) = await (
      _takeInventory(),
      machine.bootedSimulators(),
      machine.gpu(),
      FactoryHold.dataVolume(),
      hold.reason(),
    ).wait;
    // Read after the rest, whose own work would otherwise count as load.
    final (load, memory) = await (machine.load(), machine.memory()).wait;
    final MacPowerReading power = readPower();
    final MachineReading reading = _readingNow(
      load: load,
      memory: memory,
      freeDiskGB: volume.freeGB,
      power: power,
    );
    return {
      'isPaused': hold.isPaused,
      'holdReason': holdReason,
      'warnings': [
        if (volume.freeGB < FactoryHold.leastFreeDiskGB) 'Disk nearly full',
      ],
      'load': reading.load,
      // Ends with the reading above, so the charts end where the figures do.
      'vitalsHistory': [
        for (final each in [..._vitalsHistory.read(reading.at), reading])
          each.toJson(),
      ],
      'memoryTotalGB': memory.totalGB,
      'swapTotalGB': memory.swapTotalGB,
      'diskTotalGB': volume.totalGB,
      'power': power.toJson(),
      'coreCount': Platform.numberOfProcessors,
      'freeDiskGB': volume.freeGB.round(),
      'gpu': gpu,
      'services': inventory.services.loaded,
      'owners': [for (final owned in inventory.owners) owned.owner.toJson()],
      'simulators': [
        for (final MapEntry(key: udid, value: name) in simulators.entries)
          {'name': name, 'udid': udid},
      ],
      'testRuns': [
        for (final run in TestRunSlots(hold.folder).underWay(activeRoot))
          run.toJson(),
      ],
      'limits': {
        'workingFeedbackSessions': SessionBays.usualLimit,
        'testRunsAtOnce': MacLoad.now().testRunsAtOnce,
        'freeDiskGB': FactoryHold.leastFreeDiskGB,
      },
      'disk': withDisk ? await machine.diskUse(activeRoot) : null,
    };
  }

  Future<void> pause() async {
    hold.pauseFile.parent.createSync(recursive: true);
    hold.pauseFile.writeAsStringSync(DateTime.now().toUtc().toIso8601String());
  }

  /// Never this process or what started it, so a session can run this about
  /// others.
  Set<int> _ownLineage(List<MacProcess> processes) {
    final parents = {
      for (final process in processes) process.pid: process.parentPid,
    };
    final lineage = <int>{};
    int? ancestor = pid;
    while (ancestor != null && ancestor > 1 && lineage.add(ancestor)) {
      ancestor = parents[ancestor];
    }
    return lineage;
  }

  Future<void> _endOwners(List<OwnedProcesses> owners, Set<int> spared) async {
    for (final owned in owners) {
      if (owned.claudeId case final claudeId?) {
        await machine.printed(machine.claude, ['stop', claudeId]);
      }
    }
    final List<int> pids = [
      for (final owned in owners)
        for (final processId in owned.pids)
          if (!spared.contains(processId)) processId,
    ];
    for (final processId in pids) {
      Process.killPid(processId);
    }
    if (pids.isNotEmpty) await Future<void>.delayed(const Duration(seconds: 5));
    for (final processId in pids) {
      Process.killPid(processId, ProcessSignal.sigkill);
    }
  }

  /// Has the daemon drop its queue and end its runs, so that nothing starts
  /// after the kill.
  Future<void> _clearDaemonWork() async {
    final env = File(path.join(workbenchRoot, '.env'));
    final String text = env.existsSync() ? env.readAsStringSync() : '';
    String? value(String name) => RegExp(
      '^$name=["\']?([^"\'\\n]*)',
      multiLine: true,
    ).firstMatch(text)?[1];
    final String port = value('SERVER_PORT') ?? '';
    final client = http.Client();
    Future<Map<String, dynamic>> send(
      String method,
      String route, [
      Map<String, dynamic>? body,
    ]) async {
      final request =
          http.Request(
              method,
              Uri.parse(
                'http://127.0.0.1:${port.isEmpty ? '8787' : port}$route',
              ),
            )
            ..headers['authorization'] = 'Bearer ${value('SERVER_PASSWORD')}'
            ..headers['content-type'] = 'application/json';
      if (body != null) request.body = jsonEncode(body);
      final http.Response response = await http.Response.fromStream(
        await client.send(request),
      ).timeout(const Duration(seconds: 20));
      return method == 'GET'
          ? jsonDecode(response.body) as Map<String, dynamic>
          : const {};
    }

    try {
      final Map<String, dynamic> queue = await send('GET', '/deploy/queue');
      for (final waiting in queue['waiting'] as List<dynamic>? ?? const []) {
        await send(
          'DELETE',
          '/deploy/queue/${(waiting as Map<String, dynamic>)['id']}',
        );
      }
      final Object? active = queue['active'];
      for (final job in [if (active is List<dynamic>) ...active else ?active]) {
        await send(
          'DELETE',
          '/jobs/${(job as Map<String, dynamic>)['id']}/cancel',
        );
      }
      final runs = (await send('GET', '/runs'))['runs'] as List<dynamic>?;
      for (final run in (runs ?? const []).cast<Map<String, dynamic>>()) {
        await send('POST', '/runs/stop', {
          'projectId': run['projectId'],
          'deviceKey': run['deviceKey'],
        });
      }
    } on Exception {
      // The daemon is off or stuck; its processes are ended below all the same.
    } finally {
      client.close();
    }
  }

  /// Stops [target], or every stoppable owner without one or with `--all`,
  /// which stops the services too. Returns what survived.
  Future<List<FactoryOwner>> stop([String? target]) async {
    final bool isWhole = target == null || target == '--all';
    if (isWhole) {
      await pause();
      await _clearDaemonWork();
    }
    final before = await _takeInventory();
    final Set<int> spared = _ownLineage(before.processes);
    final List<OwnedProcesses> chosen = [
      for (final owned in before.owners)
        if (owned.owner.isStoppable && (isWhole || owned.owner.id == target))
          owned,
    ];
    if (!isWhole && chosen.isEmpty) {
      throw StateError(
        'Nothing stoppable is called $target. See factory status.',
      );
    }
    await _endOwners(chosen, spared);
    if (isWhole) {
      for (final udid in (await machine.bootedSimulators()).keys) {
        await machine.printed('/usr/bin/xcrun', ['simctl', 'shutdown', udid]);
      }
    }
    if (target == '--all') {
      await _stopServices(before.services, before.appPid, spared);
    }
    final after = await _takeInventory();
    return [
      for (final OwnedProcesses(:owner) in after.owners)
        if (isWhole
            ? owner.isStoppable ||
                  (target == '--all' && owner.id.startsWith('service:'))
            : owner.id == target)
          owner,
    ];
  }

  Map<String, dynamic> _readStopped() => _stoppedServices.existsSync()
      ? jsonDecode(_stoppedServices.readAsStringSync()) as Map<String, dynamic>
      : {'services': <dynamic>[]};

  Future<String> get _launchdDomain async =>
      'gui/${(await machine.printed('/usr/bin/id', ['-u'])).trim()}';

  Future<void> _stopServices(
    FactoryServices services,
    int? appPid,
    Set<int> spared,
  ) async {
    final Map<String, dynamic> earlier = _readStopped();
    _stoppedServices.writeAsStringSync(
      jsonEncode({
        'services': {
          ...earlier['services'] as List<dynamic>,
          ...services.loaded,
        }.toList(),
        'hadApp': earlier['hadApp'] == true || appPid != null,
      }),
    );
    if (appPid != null && !spared.contains(appPid)) Process.killPid(appPid);
    final String domain = await _launchdDomain;
    // The daemon last: the Factory tab may be what asked for this.
    for (final name in ['launcher', 'daemon']) {
      if (!services.loaded.contains(name)) continue;
      await machine.printed('/bin/launchctl', [
        'bootout',
        '$domain/${FactoryMachine.serviceLabels[name]}',
      ]);
    }
  }

  Future<void> resume({void Function(String line)? log}) async {
    if (hold.isPaused) hold.pauseFile.deleteSync();
    final Map<String, dynamic> stopped = _readStopped();
    final List<String> loaded = (await machine.services()).loaded;
    final String domain = await _launchdDomain;
    for (final name in (stopped['services'] as List<dynamic>).cast<String>()) {
      if (loaded.contains(name)) continue;
      final String label = FactoryMachine.serviceLabels[name]!;
      await machine.printed('/bin/launchctl', [
        'bootstrap',
        domain,
        path.join(
          Platform.environment['HOME']!,
          'Library/LaunchAgents',
          '$label.plist',
        ),
      ]);
      log?.call('Started $label');
    }
    if (stopped['hadApp'] == true) {
      await machine.printed('/usr/bin/open', ['-g', '-a', 'workbench']);
    }
    if (_stoppedServices.existsSync()) _stoppedServices.deleteSync();
  }
}
