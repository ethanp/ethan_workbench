import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'factory_report.dart';
import 'factory_style.dart';
import 'factory_utilization_chart.dart';

/// The Mac under the factory: how busy its processor has been against what to
/// aim for, and the emergency stop.
class const FactoryMachineBand({
  super.key,
  required final FactoryReport report,

  /// Null while a factory command is under way.
  required final VoidCallback? onStopSelected,
}) extends StatelessWidget {
  static const _narrowestForOneRow = 700.0;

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
                Expanded(child: _chart(height: 170)),
                SizedBox(
                  width: 170,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    spacing: ELayout.spaceXs,
                    children: [_stopButton(), _whatStopEnds(TextAlign.end)],
                  ),
                ),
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
              _chart(height: 200),
              Row(
                spacing: ELayout.spaceSm,
                children: [
                  _stopButton(),
                  Expanded(child: _whatStopEnds(TextAlign.start)),
                ],
              ),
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

  Widget _chart({required double height}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceXs,
      children: [
        SizedBox(
          height: height,
          child: FactoryUtilizationChart(report: report),
        ),
        Text(
          'Past 3 hours. Aim for the green: every core busy, little waiting.',
          style: FactoryText.note,
        ),
      ],
    );
  }

  Widget _stopButton() {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: EColors.danger,
        backgroundColor: EColors.danger.withValues(alpha: 0.14),
        side: BorderSide(color: EColors.danger.withValues(alpha: 0.5)),
        textStyle: FactoryText.control,
      ),
      onPressed: onStopSelected,
      icon: const Icon(Icons.dangerous, size: 15),
      label: const Text('Emergency stop'),
    );
  }

  Widget _whatStopEnds(TextAlign textAlign) {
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
    return Text(
      ended.isEmpty
          ? 'Nothing is running to end.'
          : 'Ends ${ended.join(', ')}. Asks first.',
      textAlign: textAlign,
      style: FactoryText.note,
    );
  }
}
