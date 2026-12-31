import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'factory_report.dart';
import 'factory_style.dart';

/// The Mac under the factory: how busy its processor is against what to aim
/// for, and the emergency stop.
class const FactoryMachineBand({
  super.key,
  required final FactoryReport report,

  /// Null while a factory command is under way.
  required final VoidCallback? onStopSelected,
}) extends StatelessWidget {
  static const _narrowestForOneRow = 700.0;

  /// The meter's right end.
  static const _metered = 300;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: EColors.surface.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(ELayout.radiusSm * 1.5),
        border: Border.all(color: EColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= _narrowestForOneRow) {
            return Row(
              spacing: ELayout.spaceLg,
              children: [
                SizedBox(width: 160, child: _title()),
                _figure(),
                Expanded(child: _meter()),
                SizedBox(width: 170, child: _stop(CrossAxisAlignment.end)),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ELayout.spaceSm,
            children: [
              Row(
                children: [
                  Expanded(child: _title()),
                  _figure(),
                ],
              ),
              _meter(),
              _stop(CrossAxisAlignment.start),
            ],
          );
        },
      ),
    );
  }

  Widget _title() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('The machine under it', style: FactoryText.sectionTitle),
        Text(
          '${report.coreCount} cores · ${report.freeDiskGB} GB free',
          style: FactoryText.note,
        ),
      ],
    );
  }

  Widget _figure() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${report.utilizationPercent}%',
          style: FactoryText.utilization.copyWith(
            color: report.utilizationZone.color,
          ),
        ),
        Text('utilization', style: FactoryText.note),
      ],
    );
  }

  Widget _meter() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceXs,
      children: [
        SizedBox(height: 16, child: _bar()),
        Row(
          children: [
            for (final zone in UtilizationZone.values)
              Expanded(
                child: Text(
                  '${zone.name} · ${zone.rangeCaption}',
                  textAlign: TextAlign.center,
                  style: FactoryText.note.copyWith(color: zone.color),
                ),
              ),
          ],
        ),
        Text(
          'Utilization is the work wanting the processor against its '
          '${report.coreCount} cores. Aim for 100–200%: every core is busy and '
          'little waits. Under that, there is room to send more. Over 200%, '
          'work waits its turn and test times are not counted.',
          textAlign: TextAlign.center,
          style: FactoryText.note,
        ),
      ],
    );
  }

  /// The three zones, with a marker at the utilization now.
  Widget _bar() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double share =
            min(report.utilizationPercent, _metered) / _metered;
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 3,
              bottom: 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final zone in UtilizationZone.values)
                      Expanded(
                        child: ColoredBox(
                          color: zone.color.withValues(alpha: 0.45),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: max(0, constraints.maxWidth * share - 4),
              top: 0,
              bottom: 0,
              width: 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: EColors.textPrimary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _stop(CrossAxisAlignment alignment) {
    final int sessionCount = report.owners
        .where((owner) => owner.isStoppable && owner.id.startsWith('session:'))
        .length;
    final int simulatorCount = report.bootedSimulators.length;
    final List<String> ended = [
      if (sessionCount > 0)
        '$sessionCount ${sessionCount == 1 ? 'session' : 'sessions'}',
      if (report.owners.any((owner) => owner.id == 'jobs'))
        'deploys and local runs',
      if (simulatorCount > 0)
        '$simulatorCount ${simulatorCount == 1 ? 'simulator' : 'simulators'}',
    ];
    return Column(
      crossAxisAlignment: alignment,
      spacing: ELayout.spaceXs,
      children: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: EColors.danger,
            backgroundColor: EColors.danger.withValues(alpha: 0.14),
            side: BorderSide(color: EColors.danger.withValues(alpha: 0.5)),
            textStyle: FactoryText.control,
          ),
          onPressed: onStopSelected,
          icon: const Icon(Icons.dangerous, size: 15),
          label: const Text('Emergency stop'),
        ),
        Text(
          ended.isEmpty
              ? 'Nothing is running to end.'
              : 'Ends ${ended.join(', ')}. Asks first.',
          textAlign: alignment == CrossAxisAlignment.end
              ? TextAlign.end
              : TextAlign.start,
          style: FactoryText.note,
        ),
      ],
    );
  }
}
