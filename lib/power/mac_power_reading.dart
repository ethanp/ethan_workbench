import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

/// macOS thermal pressure level as printed by `powermetrics --samplers thermal`.
enum ThermalPressure({
  required final EStatusTone tone,
  required final String label,
  required final IconData icon,
}) {
  nominal(
    tone: EStatusTone.success,
    label: 'No throttling',
    icon: Icons.ac_unit,
  ),
  moderate(
    tone: EStatusTone.warning,
    label: 'Light throttling',
    icon: Icons.local_fire_department,
  ),
  heavy(
    tone: EStatusTone.danger,
    label: 'Heavy throttling',
    icon: Icons.local_fire_department,
  ),
  trapping(
    tone: EStatusTone.danger,
    label: 'Severe throttling',
    icon: Icons.local_fire_department,
  ),
  sleeping(
    tone: EStatusTone.danger,
    label: 'Sleeping to cool',
    icon: Icons.local_fire_department,
  );

  /// Light blue snowflake when the chip is not throttled at all; otherwise
  /// the severity tone.
  Color get color =>
      this == nominal ? const Color(0xFF7DD3FC) : tone.foreground;
}

/// Latest Mac power and thermal state, built up one `powermetrics` line at a
/// time. Power and thermal lines arrive in the same sample but in separate
/// lines, so each is applied as it is read.
class const MacPowerReading({
  final double? packageWatts,
  final ThermalPressure? thermalPressure,

  /// `CPU_Speed_Limit` from `pmset -g therm`: 100 means full speed. Null when
  /// pmset has not reported one (it prints nothing while unthrottled).
  final int? cpuSpeedLimitPercent,
  final String? unavailableReason,
}) {
  static final RegExp _combinedPowerLine = RegExp(
    r'^Combined Power \(CPU \+ GPU \+ ANE\):\s*([\d.]+) mW',
  );
  static final RegExp _thermalPressureLine = RegExp(
    r'^Current pressure level:\s*(\w+)',
  );
  static final RegExp _cpuSpeedLimitLine = RegExp(
    r'CPU_Speed_Limit\s*=\s*(\d+)',
  );

  /// "Throttling 30%" from pmset's speed limit when it reports one below 100;
  /// otherwise the thermal pressure level's label, which macOS reports
  /// without a percentage.
  String? get throttlingLabel {
    final int? speedLimit = cpuSpeedLimitPercent;
    if (speedLimit != null && speedLimit < 100) {
      return 'Throttling ${100 - speedLimit}%';
    }
    return thermalPressure?.label;
  }

  /// Applies `pmset -g therm` output. pmset omits the `CPU_Speed_Limit` line
  /// when nothing is throttled, so a missing line means full speed.
  MacPowerReading afterPmsetOutput(String pmsetOutput) {
    final RegExpMatch? speedLimitMatch = _cpuSpeedLimitLine.firstMatch(
      pmsetOutput,
    );
    return MacPowerReading(
      packageWatts: packageWatts,
      thermalPressure: thermalPressure,
      cpuSpeedLimitPercent: speedLimitMatch == null
          ? 100
          : int.parse(speedLimitMatch.group(1)!),
    );
  }

  MacPowerReading afterLine(String line) {
    final RegExpMatch? powerMatch = _combinedPowerLine.firstMatch(line);
    if (powerMatch != null) {
      return MacPowerReading(
        packageWatts: double.parse(powerMatch.group(1)!) / 1000,
        thermalPressure: thermalPressure,
        cpuSpeedLimitPercent: cpuSpeedLimitPercent,
      );
    }
    final RegExpMatch? thermalMatch = _thermalPressureLine.firstMatch(line);
    if (thermalMatch == null) return this;
    final String levelName = thermalMatch.group(1)!;
    final ThermalPressure? pressure = ThermalPressure.values
        .where((level) => level.name == levelName.toLowerCase())
        .firstOrNull;
    if (pressure == null) {
      return MacPowerReading(
        packageWatts: packageWatts,
        cpuSpeedLimitPercent: cpuSpeedLimitPercent,
        unavailableReason: 'Unknown thermal pressure level "$levelName"',
      );
    }
    return MacPowerReading(
      packageWatts: packageWatts,
      thermalPressure: pressure,
      cpuSpeedLimitPercent: cpuSpeedLimitPercent,
    );
  }
}
