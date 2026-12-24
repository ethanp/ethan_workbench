import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_domain_appearance.dart';
import 'deploy_batch.dart';
import 'deploy_run_record.dart';

/// Batches of deploys, one line each, under a heading for each day.
class const DeployBatchList({
  super.key,

  /// Newest first.
  required final List<DeployBatch> batches,
  required final ValueChanged<DeployBatch> onBatchSelected,

  /// The row to highlight, where the selected batch is shown beside the list.
  final String? selectedBatchId,

  /// `Earlier today` where today's latest batch is shown elsewhere.
  final String todayHeading = 'Today',
}) extends StatelessWidget {
  /// Keeps text off the highlight's edge. Without a highlight, rows line up
  /// with the rest of the page.
  double get _rowInset => selectedBatchId == null ? 0 : 6;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, batch) in batches.indexed) ...[
          if (index == 0 ||
              !batch.startedAt.sameDayAs(batches[index - 1].startedAt))
            Padding(
              padding: EdgeInsets.fromLTRB(
                _rowInset,
                index == 0 ? 0 : ELayout.spaceMd,
                _rowInset,
                2,
              ),
              child: Text(_dayHeading(batch.startedAt), style: EText.cardTitle),
            ),
          _BatchRow(
            batch: batch,
            selected: batch.id == selectedBatchId,
            inset: _rowInset,
            onSelected: () => onBatchSelected(batch),
          ),
        ],
      ],
    );
  }

  String _dayHeading(DateTime day) =>
      day.isToday ? todayHeading : day.relativeDayOrDate;
}

/// Start time, apps, outcome.
class const _BatchRow({
  required final DeployBatch batch,
  required final bool selected,
  required final double inset,
  required final VoidCallback onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // Wide enough for "12:37 AM", so every row's apps start together.
    final double timeWidth = MediaQuery.textScalerOf(context)
        .scale(ELayout.typeSize(70));
    return Material(
      color: selected
          ? EColors.accent.withValues(alpha: 0.22)
          : Colors.transparent,
      child: InkWell(
        onTap: onSelected,
        child: Container(
          constraints: BoxConstraints(minHeight: ELayout.typeSize(30)),
          padding: EdgeInsets.symmetric(horizontal: inset),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: EColors.border)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: timeWidth,
                child: Text(
                  batch.startedAt.clockTime(),
                  style: EText.body.small.tertiary.copyWith(height: 1.4),
                ),
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(_appsCaption, style: EText.label.medium),
                ),
              ),
              ELayout.hSpace.sm,
              Text(
                batch.shortVerdict,
                style: EText.body.small.copyWith(
                  height: 1.4,
                  color: batch.outcome == DeployOutcome.failed
                      ? EColors.danger
                      : EColors.textTertiary,
                ),
              ),
              ELayout.hSpace.sm,
              Icon(
                batch.outcome.icon,
                size: ELayout.typeSize(14),
                color: batch.outcome.statusTone.foreground,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Up to three names, else `books, finances +7`.
  String get _appsCaption {
    final List<String> appNames = batch.appNames;
    if (appNames.length <= 3) return appNames.join(', ');
    return '${appNames.take(2).join(', ')} +${appNames.length - 2}';
  }
}
