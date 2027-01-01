import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/machine_vitals_history.dart';

void main() {
  test('the vitals history keeps the past 3 hours, oldest first', () async {
    final Directory scratch = await Directory.systemTemp.createTemp(
      'vitals-history-',
    );
    addTearDown(() => scratch.delete(recursive: true));
    final history = MachineVitalsHistory(
      File(path.join(scratch.path, 'nested', 'vitals-history.json')),
    );
    DateTime hour(int hours) => DateTime.fromMillisecondsSinceEpoch(
      Duration(hours: hours).inMilliseconds,
    );
    MachineReading reading(DateTime at, double load) => MachineReading(
      at: at,
      load: load,
      memoryUsedGB: 11,
      swapUsedGB: 1,
      freeDiskGB: 58,
    );
    List<(DateTime, double)> readAt(int hours) => [
      for (final reading in history.read(hour(hours)))
        (reading.at, reading.load),
    ];

    expect(readAt(10), isEmpty);
    history
      ..record(reading(hour(6), 2))
      ..record(reading(hour(8), 5))
      ..record(reading(hour(10), 9));
    expect(readAt(10), [(hour(8), 5), (hour(10), 9)]);
    expect(readAt(12), [(hour(10), 9)]);
  });
}
