import 'dart:math';

import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../power/mac_power_reading.dart';
import 'factory_hold.dart';
import 'factory_report.dart';
import 'factory_style.dart';
import 'factory_utilization_chart.dart';
import 'factory_vital_chart.dart';

/// What the Mac under the factory is read for, in the strip's order.
enum MachineVital({required final String title, required final Color color}) {
  processor(title: 'Processor', color: EColors.textPrimary),
  memory(title: 'Memory free', color: EColors.accentGlow),
  swap(title: 'Swap', color: EColors.warning),
  disk(title: 'Disk free', color: EColors.textPrimary),
  chipPower(title: 'Chip power', color: Color(0xFFF0915A)),
  heat(title: 'Heat', color: Color(0xFF7DD3FC)),
}

extension ThermalPressureColor on ThermalPressure {
  Color get color => switch (this) {
    ThermalPressure.nominal => MachineVital.heat.color,
    ThermalPressure.moderate => EColors.warning,
    ThermalPressure.heavy ||
    ThermalPressure.trapping ||
    ThermalPressure.sleeping => EColors.danger,
  };
}

/// A tile for each [MachineVital], always in sight; selecting one charts its
/// past 3 hours under the strip.
class const FactoryVitalsStrip({super.key, required final FactoryReport report})
    extends StatefulWidget {
  @override
  State<FactoryVitalsStrip> createState() => _FactoryVitalsStripState();
}

class _FactoryVitalsStripState() extends State<FactoryVitalsStrip> {
  /// Narrower than this, the six tiles take two rows.
  static const _narrowestForOneRow = 700.0;
  static const _historyHeight = 150.0;

  /// Roughly the M3 MacBook Air's sustained ceiling.
  static const _leastTopWatts = 20.0;

  MachineVital? _charted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceSm,
      children: [_tiles(), if (_charted case final charted?) _history(charted)],
    );
  }

  Widget _tiles() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final int columns = constraints.maxWidth >= _narrowestForOneRow ? 6 : 3;
        return Column(
          spacing: ELayout.spaceXs,
          children: [
            for (final row in MachineVital.values.slices(columns))
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: ELayout.spaceXs,
                  children: [
                    for (final vital in row) Expanded(child: _tile(vital)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _tile(MachineVital vital) {
    final (String figure, String detail, Color figureColor) = _readingOf(vital);
    final bool isCharted = vital == _charted;
    final Widget tile = Semantics(
      selected: isCharted,
      child: Material(
        color: isCharted
            ? vital.color.withValues(alpha: 0.15)
            : EColors.surface.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ELayout.radiusSm * 1.5),
          side: BorderSide(color: isCharted ? vital.color : EColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _charted = isCharted ? null : vital),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(vital.title, style: FactoryText.note),
                Text(
                  figure,
                  style: FactoryText.vitalFigure.copyWith(color: figureColor),
                ),
                Text(detail, style: FactoryText.note),
              ],
            ),
          ),
        ),
      ),
    );
    final String? unavailableReason = widget.report.power.unavailableReason;
    if (unavailableReason == null ||
        (vital != MachineVital.chipPower && vital != MachineVital.heat)) {
      return tile;
    }
    return Tooltip(message: unavailableReason, child: tile);
  }

  /// The figure, what puts it in proportion, and the figure's color.
  (String, String, Color) _readingOf(MachineVital vital) {
    final FactoryReport report = widget.report;
    final MachineReading latest = report.latestReading;
    final MacPowerReading power = report.power;
    final String unmeasured = power.unavailableReason == null
        ? 'not read yet'
        : 'unavailable';
    return switch (vital) {
      MachineVital.processor => (
        '${report.utilizationPercent}%',
        switch (report.utilizationZone) {
          UtilizationZone.spare => 'room to spare',
          UtilizationZone.target => 'on target',
          UtilizationZone.overloaded => 'overloaded',
        },
        report.utilizationZone.color,
      ),
      MachineVital.memory => (
        '${(report.memoryTotalGB - latest.memoryUsedGB).toStringAsFixed(1)} GB',
        '${latest.memoryUsedGB.toStringAsFixed(1)} of '
            '${report.memoryTotalGB.round()} used',
        vital.color,
      ),
      MachineVital.swap => (
        '${latest.swapUsedGB.toStringAsFixed(1)} GB',
        'used of ${report.swapTotalGB.toStringAsFixed(0)} GB',
        vital.color,
      ),
      MachineVital.disk => (
        '${report.freeDiskGB} GB',
        'of ${report.diskTotalGB.round()} GB',
        report.freeDiskGB < FactoryHold.leastFreeDiskGB
            ? EColors.danger
            : vital.color,
      ),
      MachineVital.chipPower => switch (power.packageWatts) {
        final double watts => (
          '${watts.toStringAsFixed(1)} W',
          'average ${_averageWatts.toStringAsFixed(1)} W',
          vital.color,
        ),
        null => ('n/a', unmeasured, EColors.textMuted),
      },
      MachineVital.heat => switch (power.thermalPressure) {
        final ThermalPressure pressure => (
          pressure.heatWord,
          switch (power.cpuSpeedLimitPercent) {
            final int limit when limit < 100 => 'Throttling ${100 - limit}%',
            _ => pressure.label,
          },
          pressure.color,
        ),
        null => ('n/a', unmeasured, EColors.textMuted),
      },
    };
  }

  /// Over the past 3 hours; the latest sample alone before any is recorded.
  double get _averageWatts {
    final List<double> watts = [
      for (final reading in widget.report.vitalsHistory) ?reading.chipWatts,
    ];
    return watts.isEmpty ? widget.report.power.packageWatts! : watts.average;
  }

  Widget _history(MachineVital vital) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 6, 10),
      decoration: BoxDecoration(
        color: EColors.surface.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(ELayout.radiusSm * 1.5),
        border: Border.all(color: EColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(_historyCaption(vital), style: FactoryText.note),
              ),
              IconButton(
                tooltip: 'Close history',
                visualDensity: VisualDensity.compact,
                iconSize: 15,
                color: EColors.textMuted,
                onPressed: () => setState(() => _charted = null),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          SizedBox(height: _historyHeight, child: _chart(vital)),
        ],
      ),
    );
  }

  String _historyCaption(MachineVital vital) {
    final FactoryReport report = widget.report;
    return switch (vital) {
      MachineVital.processor =>
        'Utilization of ${report.coreCount} cores, past 3 hours. Aim for the '
            'green: every core busy, little waiting.',
      MachineVital.memory =>
        'Memory used of ${report.memoryTotalGB.round()} '
            'GB, past 3 hours.',
      MachineVital.swap => 'Swap used, past 3 hours.',
      MachineVital.disk =>
        'Disk free, past 3 hours. New work waits under '
            '${FactoryHold.leastFreeDiskGB} GB.',
      MachineVital.chipPower =>
        'Power drawn by the CPU, GPU and Neural Engine, past 3 hours.',
      MachineVital.heat =>
        'How hard macOS slowed the chip to stay cool, past '
            '3 hours.',
    };
  }

  Widget _chart(MachineVital vital) {
    final FactoryReport report = widget.report;
    if (vital == MachineVital.processor) {
      return FactoryUtilizationChart(report: report);
    }
    final (
      double? Function(MachineReading) measure,
      double axisTop,
      Map<double, String> heightLabels,
    ) = switch (vital) {
      MachineVital.processor => throw StateError('Charted by zones'),
      MachineVital.memory => (
        (MachineReading reading) => reading.memoryUsedGB,
        report.memoryTotalGB,
        _halves(report.memoryTotalGB),
      ),
      MachineVital.swap => (
        (MachineReading reading) => reading.swapUsedGB,
        max(1, report.swapTotalGB),
        _halves(max(1, report.swapTotalGB)),
      ),
      MachineVital.disk => (
        (MachineReading reading) => reading.freeDiskGB,
        report.diskTotalGB,
        _halves(report.diskTotalGB),
      ),
      MachineVital.chipPower => () {
        final double top = [
          _leastTopWatts,
          for (final reading in report.vitalsHistory) ?reading.chipWatts,
        ].max;
        return (
          (MachineReading reading) => reading.chipWatts,
          top,
          _halves(top),
        );
      }(),
      MachineVital.heat => (
        (MachineReading reading) => reading.thermalPressure?.index.toDouble(),
        ThermalPressure.sleeping.index.toDouble(),
        // Short words: the chart's left margin holds no more.
        {
          ThermalPressure.nominal.index.toDouble(): 'Cool',
          ThermalPressure.heavy.index.toDouble(): 'Hot',
          ThermalPressure.sleeping.index.toDouble(): 'Max',
        },
      ),
    };
    return FactoryVitalChart(
      readings: report.vitalsHistory,
      lines: [VitalLine(color: vital.color, measure: measure)],
      axisTop: axisTop,
      heightLabels: heightLabels,
    );
  }

  Map<double, String> _halves(double top) => {
    for (final height in [0.0, top / 2, top]) height: '${height.round()}',
  };
}
