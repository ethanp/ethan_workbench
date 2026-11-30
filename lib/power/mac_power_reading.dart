import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';

/// macOS thermal pressure level as printed by `powermetrics --samplers thermal`.
enum ThermalPressure({required final EStatusTone tone}) {
  nominal(tone: EStatusTone.success),
  moderate(tone: EStatusTone.warning),
  heavy(tone: EStatusTone.danger),
  trapping(tone: EStatusTone.danger),
  sleeping(tone: EStatusTone.danger);

  String get label => nameAsCapitalizedWords;
}

/// Latest Mac power and thermal state, built up one `powermetrics` line at a
/// time. Power and thermal lines arrive in the same sample but in separate
/// lines, so each is applied as it is read.
class const MacPowerReading({
  final double? packageWatts,
  final ThermalPressure? thermalPressure,
  final String? unavailableReason,
}) {
  static final RegExp _combinedPowerLine = RegExp(
    r'^Combined Power \(CPU \+ GPU \+ ANE\):\s*([\d.]+) mW',
  );
  static final RegExp _thermalPressureLine = RegExp(
    r'^Current pressure level:\s*(\w+)',
  );

  MacPowerReading afterLine(String line) {
    final RegExpMatch? powerMatch = _combinedPowerLine.firstMatch(line);
    if (powerMatch != null) {
      return MacPowerReading(
        packageWatts: double.parse(powerMatch.group(1)!) / 1000,
        thermalPressure: thermalPressure,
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
        unavailableReason: 'Unknown thermal pressure level "$levelName"',
      );
    }
    return MacPowerReading(
      packageWatts: packageWatts,
      thermalPressure: pressure,
    );
  }
}
