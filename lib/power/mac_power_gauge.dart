import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'mac_power_monitor.dart';
import 'mac_power_reading.dart';

/// Header gauge: package watts (CPU + GPU + ANE) as a vertical bar, colored by
/// thermal pressure.
class const MacPowerGauge({super.key, required final MacPowerMonitor monitor})
    extends StatelessWidget {
  /// Bar is full at this draw: roughly the M3 MacBook Air's sustained ceiling.
  static const _fullBarWatts = 20.0;

  /// Taller than the mono text's line height (13.5 x 1.45) so it is not clipped.
  static const _gaugeHeight = 24.0;
  static const _barLength = 18.0;
  static const _thermalIconSize = 16.0;

  /// Digits sit slightly below the text box's centre (line height is taller
  /// than the glyphs), so the icon drops to line up with them.
  static const _thermalIconDrop = 1.5;
  static const _coldColor = Color(0xFF7DD3FC);
  static const _warmColor = Color(0xFFFBBF24);
  static const _hotColor = Color(0xFFEF4444);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MacPowerReading>(
      valueListenable: monitor.reading,
      builder: (context, reading, _) {
        final String? unavailableReason = reading.unavailableReason;
        if (unavailableReason != null) return _unavailable(unavailableReason);
        return _gauge(context, reading);
      },
    );
  }

  /// Cold blue at idle through amber to red at [_fullBarWatts]; goes via
  /// amber because a direct blue-to-red blend turns muddy purple.
  Color _heatColor(double? watts) {
    final double heat = ((watts ?? 0) / _fullBarWatts).clamp(0.0, 1.0);
    if (heat < 0.5) return Color.lerp(_coldColor, _warmColor, heat * 2)!;
    return Color.lerp(_warmColor, _hotColor, (heat - 0.5) * 2)!;
  }

  Widget _unavailable(String reason) {
    return Tooltip(
      message: reason,
      child: Text('power n/a', style: EText.caption.inChartFont),
    );
  }

  /// Fills bottom to top: a quarter turn counter-clockwise maps the bar's
  /// left-to-right fill onto upward, and keeps the bar 6 wide to spare
  /// horizontal space.
  Widget _verticalWattsBar({required double? watts, required Color color}) {
    return RotatedBox(
      quarterTurns: 3,
      child: SizedBox(
        width: _barLength,
        height: 6,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: ((watts ?? 0) / _fullBarWatts).clamp(0.0, 1.0),
            color: color,
            backgroundColor: EColors.textMuted.withValues(alpha: 0.3),
          ),
        ),
      ),
    );
  }

  /// Fixed width and height, whether or not data has arrived: the watts sit in
  /// a box sized to their widest possible text and the thermal icon has a fixed
  /// size, so the header does not shift as the first reading and thermal level
  /// load.
  Widget _gauge(BuildContext context, MacPowerReading reading) {
    final double? watts = reading.packageWatts;
    final ThermalPressure? pressure = reading.thermalPressure;
    final Color color = pressure?.color ?? EStatusTone.muted.foreground;
    final double wattsWidth = '88.8 W'.laidOutWidthIn(context, EText.mono);
    final double gaugeWidth = 6 + 8 + wattsWidth + 6 + _thermalIconSize;
    return Tooltip(
      message:
          'Power the Mac\'s chip is drawing right now: CPU, GPU and Neural '
          'Engine together, averaged over 15 seconds. The bar fills upward and '
          'is full at ${_fullBarWatts.toStringAsFixed(0)} W.\n'
          'The watts text runs from cold blue to hot red with the draw.\n'
          'Icon on the right: whether macOS is slowing the chip down to stay '
          'cool (snowflake means not at all). The percentage is how far below '
          'full speed macOS has capped the CPU; when it reports none, the '
          'thermal level is shown instead.\n'
          'Now: ${reading.throttlingLabel ?? 'reading thermal level'}.',
      child: SizedBox(
        width: gaugeWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              'Chip power',
              style: EText.caption.inChartFont.copyWith(
                fontSize: 10,
                height: 1.2,
                color: EColors.textMuted,
              ),
            ),
            SizedBox(
              height: _gaugeHeight,
              width: gaugeWidth,
              child: watts == null
                  ? _loadingCaption()
                  : _loadedGauge(
                      watts: watts,
                      pressure: pressure,
                      color: color,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _loadingCaption() {
    return Align(
      alignment: Alignment.centerRight,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          'power draw data loading',
          style: EText.caption.inChartFont.copyWith(color: EColors.textMuted),
        ),
      ),
    );
  }

  /// Packed against the right edge so the value sits right beside the icon;
  /// any spare width from the fixed gauge size falls on the left.
  Widget _loadedGauge({
    required double watts,
    required ThermalPressure? pressure,
    required Color color,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _verticalWattsBar(watts: watts, color: color),
        const SizedBox(width: 8),
        Text(
          '${watts.toStringAsFixed(1)} W',
          style: EText.mono.copyWith(color: _heatColor(watts)),
        ),
        const SizedBox(width: 6),
        SizedBox.square(
          dimension: _thermalIconSize,
          child: pressure == null
              ? null
              : Transform.translate(
                  offset: const Offset(0, _thermalIconDrop),
                  child: Icon(
                    pressure.icon,
                    size: _thermalIconSize,
                    color: color,
                  ),
                ),
        ),
      ],
    );
  }
}
