import 'dart:convert';
import 'dart:io';

import 'factory_report.dart';

/// The Mac's vitals over the past 3 hours, for the Factory's charts. The daemon
/// records them once a minute; time the Mac sleeps has none.
class const MachineVitalsHistory(final File file) {
  static const _kept = Duration(hours: 3);

  /// The readings of the 3 hours up to [now], oldest first.
  List<MachineReading> read(DateTime now) {
    if (!file.existsSync()) return [];
    return [
      for (final json in jsonDecode(file.readAsStringSync()) as List<dynamic>)
        if (MachineReading.fromJson(json as Map<String, dynamic>)
            case final reading
            when !reading.at.isAfter(now) &&
                now.difference(reading.at) <= _kept)
          reading,
    ];
  }

  /// Appends [reading] and drops the ones older than 3 hours before it.
  void record(MachineReading reading) {
    final List<MachineReading> readings = [...read(reading.at), reading];
    file.parent.createSync(recursive: true);
    // Renamed into place, so a status read never sees half a file.
    File('${file.path}.writing')
      ..writeAsStringSync(
        jsonEncode([for (final each in readings) each.toJson()]),
      )
      ..renameSync(file.path);
  }
}
