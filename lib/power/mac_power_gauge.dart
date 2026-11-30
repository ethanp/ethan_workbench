import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'mac_power_monitor.dart';
import 'mac_power_reading.dart';

/// Header gauge: package watts (CPU + GPU + ANE) as a bar, colored by
/// thermal pressure.
class const MacPowerGauge({super.key, required final MacPowerMonitor monitor})
    extends StatelessWidget {
  /// Bar is full at this draw: roughly the M3 MacBook Air's sustained ceiling.
  static const _fullBarWatts = 20.0;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MacPowerReading>(
      valueListenable: monitor.reading,
      builder: (context, reading, _) {
        final String? unavailableReason = reading.unavailableReason;
        if (unavailableReason != null) return _unavailable(unavailableReason);
        return _gauge(reading);
      },
    );
  }

  Widget _unavailable(String reason) {
    return Tooltip(
      message: reason,
      child: Text('power n/a', style: EText.caption),
    );
  }

  Widget _gauge(MacPowerReading reading) {
    final double? watts = reading.packageWatts;
    final ThermalPressure? pressure = reading.thermalPressure;
    final Color color =
        (pressure?.tone ?? EStatusTone.muted).foreground;
    return Tooltip(
      message: 'Package power · thermal pressure ${pressure?.label ?? '…'}',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 48,
            height: 6,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: ((watts ?? 0) / _fullBarWatts).clamp(0.0, 1.0),
                color: color,
                backgroundColor: EStatusTone.muted.background,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            watts == null ? '…' : '${watts.toStringAsFixed(1)} W',
            style: EText.mono,
          ),
          const SizedBox(width: 6),
          Text(pressure?.label ?? '', style: EText.caption.copyWith(color: color)),
        ],
      ),
    );
  }
}
