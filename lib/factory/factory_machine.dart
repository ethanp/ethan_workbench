import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;

import 'build_sweep.dart';
import 'mac_memory.dart';

/// A process as `ps` lists it.
class const MacProcess({
  required final int pid,
  required final int parentPid,
  required final double cpuPercent,
  required final int memoryKB,
  required final String command,
});

/// A Claude Code session with a process of its own.
class const ClaudeProcess({
  required final int pid,
  required final bool isBackground,

  /// What `claude stop` takes, for a background session.
  required final String? id,
  required final String sessionId,
  required final String name,
});

/// The launchd jobs that are loaded, and the pid of each that runs.
class const FactoryServices({
  required final List<String> loaded,
  final int? daemonPid,
  final int? launcherPid,
});

/// What this Mac is running and holding, for the factory inventory.
class const FactoryMachine() {
  static const serviceLabels = {
    'daemon': 'com.ethan.workbench.daemon',
    'launcher': 'com.ethan.feedback-sessions',
  };

  String get claude {
    final String local = path.join(
      Platform.environment['HOME']!,
      '.local/bin/claude',
    );
    return File(local).existsSync() ? local : 'claude';
  }

  /// What a command printed, or [otherwise] when it printed nothing: one
  /// unreadable source never hides the rest. lsof and du exit nonzero and still
  /// print what they could read.
  Future<String> printed(
    String command,
    List<String> arguments, {
    String otherwise = '',
  }) async {
    try {
      final Process started = await Process.start(command, arguments);
      final Future<String> output = started.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      started.stderr.drain<void>().ignore();
      await started.exitCode.timeout(
        const Duration(minutes: 1),
        onTimeout: () {
          started.kill();
          return -1;
        },
      );
      final String text = await output;
      return text.isEmpty ? otherwise : text;
    } on ProcessException {
      return otherwise;
    }
  }

  Future<List<MacProcess>> processes() async {
    final String listed = await printed('/bin/ps', [
      '-axww',
      '-o',
      'pid=,ppid=,%cpu=,rss=,command=',
    ]);
    final row = RegExp(r'^\s*(\d+)\s+(\d+)\s+([\d.]+)\s+(\d+)\s+(.*)$');
    return [
      for (final line in listed.split('\n'))
        if (row.firstMatch(line) case final fields?)
          MacProcess(
            pid: int.parse(fields[1]!),
            parentPid: int.parse(fields[2]!),
            cpuPercent: double.parse(fields[3]!),
            memoryKB: int.parse(fields[4]!),
            command: fields[5]!,
          ),
    ];
  }

  Future<List<ClaudeProcess>> sessions() async {
    final listed = jsonDecode(
      await printed(claude, ['agents', '--json'], otherwise: '[]'),
    ) as List<dynamic>;
    return [
      for (final session in listed.cast<Map<String, dynamic>>())
        if (session['pid'] case final int sessionPid)
          ClaudeProcess(
            pid: sessionPid,
            isBackground: session['kind'] == 'background',
            id: session['id'] as String?,
            sessionId: '${session['sessionId']}',
            name: '${session['name']}',
          ),
    ];
  }

  Future<FactoryServices> services() async {
    final List<List<String>> rows = [
      for (final line in (await printed('/bin/launchctl', [
        'list',
      ])).split('\n'))
        line.split('\t'),
    ];
    final loaded = <String>[];
    final pids = <String, int>{};
    for (final MapEntry(key: name, value: label) in serviceLabels.entries) {
      final List<String>? row = rows
          .where((fields) => fields.length > 2 && fields[2] == label)
          .firstOrNull;
      if (row == null) continue;
      loaded.add(name);
      if (row.first != '-') pids[name] = int.parse(row.first);
    }
    return FactoryServices(
      loaded: loaded,
      daemonPid: pids['daemon'],
      launcherPid: pids['launcher'],
    );
  }

  Future<MacMemory> memory() async {
    final (vmStat, sysctl) = await (
      printed('/usr/bin/vm_stat', []),
      printed('/usr/sbin/sysctl', ['-n', 'hw.memsize', 'vm.swapusage']),
    ).wait;
    return MacMemory.fromSystemOutput(vmStat: vmStat, sysctl: sysctl);
  }

  Future<int?> appPid() async => int.tryParse(
    (await printed('/usr/bin/pgrep', ['-x', 'workbench'])).split('\n').first,
  );

  Future<Map<int, String>> workingFolders(List<int> pids) async {
    final folders = <int, String>{};
    if (pids.isEmpty) return folders;
    final String listed = await printed('/usr/sbin/lsof', [
      '-a',
      '-d',
      'cwd',
      '-Fpn',
      '-p',
      pids.join(','),
    ]);
    int? processId;
    for (final line in listed.split('\n')) {
      if (line.startsWith('p')) processId = int.parse(line.substring(1));
      if (line.startsWith('n') && processId != null) {
        folders[processId] = line.substring(1);
      }
    }
    return folders;
  }

  /// Name by udid.
  Future<Map<String, String>> bootedSimulators() async {
    final listed = jsonDecode(
      await printed('/usr/bin/xcrun', [
        'simctl',
        'list',
        'devices',
        'booted',
        '-j',
      ], otherwise: '{"devices":{}}'),
    ) as Map<String, dynamic>;
    return {
      for (final runtime in (listed['devices'] as Map<String, dynamic>).values)
        for (final device
            in (runtime as List<dynamic>).cast<Map<String, dynamic>>())
          device['udid'] as String: device['name'] as String,
    };
  }

  /// Each app's share of the GPU over a second, above 1%, and the whole
  /// device's, as `factory status --json` gives them.
  Future<Map<String, dynamic>> gpu() async {
    Future<Map<String, int>> spent() async {
      final totals = <String, int>{};
      String? creator;
      final String listed = await printed('/usr/sbin/ioreg', [
        '-r',
        '-c',
        'IOAccelerator',
        '-l',
        '-w0',
      ]);
      final creatorLine = RegExp('"IOUserClientCreator" = "pid \\d+, ([^"]*)"');
      final spentNanoseconds = RegExp('"accumulatedGPUTime"=(\\d+)');
      for (final line in listed.split('\n')) {
        creator = creatorLine.firstMatch(line)?[1] ?? creator;
        if (creator == null) continue;
        for (final match in spentNanoseconds.allMatches(line)) {
          totals[creator] = (totals[creator] ?? 0) + int.parse(match[1]!);
        }
      }
      return totals;
    }

    final Map<String, int> before = await spent();
    final elapsed = Stopwatch()..start();
    await Future<void>.delayed(const Duration(seconds: 1));
    final Map<String, int> after = await spent();
    final int elapsedNanoseconds = elapsed.elapsedMicroseconds * 1000;
    final Match? device = RegExp('"Device Utilization %"=(\\d+)').firstMatch(
      await printed('/usr/sbin/ioreg', [
        '-r',
        '-d',
        '1',
        '-c',
        'IOAccelerator',
      ]),
    );
    final apps = [
      for (final MapEntry(key: name, value: total) in after.entries)
        (
          name,
          ((total - (before[name] ?? 0)) / elapsedNanoseconds * 100).round(),
        ),
    ]..sort((left, right) => right.$2.compareTo(left.$2));
    return {
      'devicePercent': device == null ? null : int.parse(device[1]!),
      'apps': [
        for (final (name, percent) in apps)
          if (percent > 1) {'name': name, 'percent': percent},
      ],
    };
  }

  /// The processor's load averaged over the past minute.
  Future<double> load() async => double.parse(
    // Printed as `{ 1.93 2.10 2.31 }`.
    (await printed('/usr/sbin/sysctl', ['-n', 'vm.loadavg'])).split(' ')[1],
  );

  /// What the factory keeps on disk, largest first. `isRegenerable` is what a
  /// build or a download makes again. Feedback copies hold work, and are mostly
  /// clones that take less than their size.
  Future<List<Map<String, dynamic>>> diskUse(String activeRoot) async {
    Map<String, dynamic> group(
      String name,
      double gigabytes, {
      required bool isRegenerable,
    }) => {
      'name': name,
      'isRegenerable': isRegenerable,
      'gigabytes': (gigabytes * 10).round() / 10,
    };

    Future<Map<String, dynamic>> measured(
      String name,
      List<String> folders, {
      required bool isRegenerable,
    }) async {
      final List<String> present = [
        for (final folder in folders)
          if (Directory(folder).existsSync()) folder,
      ];
      final String listed = present.isEmpty
          ? ''
          : await printed('/usr/bin/du', ['-sk', ...present]);
      final int kilobytes = listed
          .split('\n')
          .fold(
            0,
            (sum, line) => sum + (int.tryParse(line.split('\t').first) ?? 0),
          );
      return group(
        name,
        kilobytes / pow(1024, 2),
        isRegenerable: isRegenerable,
      );
    }

    final List<Map<String, dynamic>> groups = await Future.wait([
      measured('Build output', [
        for (final app in packagesWithBuildOutput(
          path.join(activeRoot, 'Flutter'),
        ))
          path.join(app, 'build'),
      ], isRegenerable: true),
      measured('Xcode derived data', [
        path.join(
          Platform.environment['HOME']!,
          'Library/Developer/Xcode/DerivedData',
        ),
      ], isRegenerable: true),
      measured('Temporary files', [
        Directory.systemTemp.path,
      ], isRegenerable: false),
      measured('Feedback copies', [
        path.join(activeRoot, '.feedback_copies'),
      ], isRegenerable: false),
    ]);
    final runtimes = jsonDecode(
      await printed('/usr/bin/xcrun', [
        'simctl',
        'runtime',
        'list',
        '-j',
      ], otherwise: '{}'),
    ) as Map<String, dynamic>;
    final num runtimeBytes = runtimes.values.fold(
      0,
      (sum, runtime) =>
          sum + ((runtime as Map<String, dynamic>)['sizeBytes'] as num),
    );
    return [
      ...groups,
      group(
        'Simulator runtimes',
        runtimeBytes / pow(1024, 3),
        isRegenerable: true,
      ),
    ]..sort(
      (left, right) =>
          (right['gigabytes'] as double).compareTo(left['gigabytes'] as double),
    );
  }
}
