import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/load_history.dart';

void main() {
  test('the load history keeps the past 3 hours, oldest first', () async {
    final Directory scratch = await Directory.systemTemp.createTemp(
      'load-history-',
    );
    addTearDown(() => scratch.delete(recursive: true));
    final history = LoadHistory(
      File(path.join(scratch.path, 'nested', 'load-history.json')),
    );
    DateTime hour(int hours) => DateTime.fromMillisecondsSinceEpoch(
      Duration(hours: hours).inMilliseconds,
    );
    List<(DateTime, double)> readAt(int hours) => [
      for (final reading in history.read(hour(hours)))
        (reading.at, reading.load),
    ];

    expect(readAt(10), isEmpty);
    history
      ..record(LoadReading(at: hour(6), load: 2))
      ..record(LoadReading(at: hour(8), load: 5))
      ..record(LoadReading(at: hour(10), load: 9));
    expect(readAt(10), [(hour(8), 5), (hour(10), 9)]);
    expect(readAt(12), [(hour(10), 9)]);
  });
}
