import 'package:ethan_ui/ethan_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';
import 'campaign_style.dart';

/// One opportunity: what it makes easier, what it is worth and what it rests
/// on. Once decided it shows where that stands instead.
class const OpportunityCard({
  super.key,
  required final Opportunity opportunity,
  required final bool isActing,

  /// Null where the campaign files it itself.
  required final VoidCallback? onFileSelected,

  /// With why, or empty.
  required final ValueChanged<String> onDismissSelected,
  required final VoidCallback onRevertSelected,
  required final ValueChanged<String> onFiledItemSelected,
}) extends StatefulWidget {
  @override
  State<OpportunityCard> createState() => _OpportunityCardState();
}

class _OpportunityCardState() extends State<OpportunityCard> {
  final TextEditingController _reason = TextEditingController();
  bool _showsEvidence = false;
  bool _isDismissing = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Opportunity opportunity = widget.opportunity;
    final bool isDecided =
        opportunity.dismissedAt != null || opportunity.filedItemId != null;
    return ECard(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            opportunity.title,
            style: CampaignText.name.copyWith(
              color:
                  isDecided || opportunity.kind == OpportunityKind.notWorthDoing
                  ? EColors.textMuted
                  : null,
            ),
          ),
          if (isDecided) ..._decided() else ..._undecided(),
          if (_isDismissing) _reasonField(),
        ],
      ),
    );
  }

  List<Widget> _decided() {
    final Opportunity opportunity = widget.opportunity;
    final String? filedItemId = opportunity.filedItemId;
    final OpportunityOutcome? outcome = opportunity.outcome;
    return [
      if (opportunity.dismissedAt != null)
        Text(
          opportunity.dismissedReason.isEmpty
              ? 'Dismissed'
              : 'Dismissed: ${opportunity.dismissedReason}',
          style: CampaignText.note,
        ),
      if (opportunity.progress case final progress?)
        Text(
          progress.said,
          style: CampaignText.body.copyWith(color: progress.color),
        ),
      if (outcome != null) ...[
        if (outcome.before.isNotEmpty || outcome.after.isNotEmpty)
          Text(
            '${outcome.before} → ${outcome.after}',
            style: CampaignText.body,
          ),
        Text(outcome.why, style: CampaignText.note),
      ],
      if (_showsEvidence) ..._evidenceLines,
      Wrap(
        spacing: 4,
        children: [
          if (filedItemId != null)
            _action(
              opportunity.progress == null
                  ? 'Filed as feedback ›'
                  : 'The change ›',
              () => widget.onFiledItemSelected(filedItemId),
            ),
          if (opportunity.progress == OpportunityProgress.building &&
              opportunity.isDismissible)
            _dismissAction,
          if (opportunity.isRevertible)
            _action('Revert', widget.onRevertSelected),
          if (opportunity.revertItemId case final revertItemId?)
            _action(
              'Revert filed ›',
              () => widget.onFiledItemSelected(revertItemId),
            ),
          if (_evidence.isNotEmpty) _evidenceToggle,
        ],
      ),
    ];
  }

  List<Widget> _undecided() {
    final Opportunity opportunity = widget.opportunity;
    return [
      Text(opportunity.problem, style: CampaignText.body),
      if (opportunity.kind != OpportunityKind.notWorthDoing) ...[
        ELayout.vSpace.xs,
        Text(
          '${opportunity.task}: ${opportunity.effortNow} → '
          '${opportunity.effortAfter}',
          style: CampaignText.body,
        ),
        if (opportunity.kind == OpportunityKind.designQuestion)
          Text(
            'Serves ${opportunity.serves} · strains ${opportunity.strains}',
            style: CampaignText.note,
          ),
        if (opportunity.approval == OpportunityApproval.question)
          Text(
            'Asks you first: ${opportunity.approvalReason}',
            style: CampaignText.note.copyWith(color: EColors.warning),
          ),
        Text(
          [
            opportunity.benefit,
            if (opportunity.cost case final cost?) '${cost.name} cost',
            if (opportunity.confidence case final confidence?)
              '${confidence.name} confidence',
          ].join(' · '),
          style: CampaignText.note,
        ),
      ],
      if (_showsEvidence) ..._evidenceLines,
      Wrap(
        spacing: 4,
        children: [
          if (opportunity.kind != OpportunityKind.notWorthDoing) ...[
            if (widget.onFileSelected case final onFileSelected?)
              _action('File it', onFileSelected),
            _dismissAction,
          ],
          if (_evidence.isNotEmpty) _evidenceToggle,
        ],
      ),
    ];
  }

  /// What it rests on, and the journey runs its figures come from.
  List<String> get _evidence {
    String dated(String when, JourneyRun run) =>
        '$when, ${DateFormat.MMMd().add_jm().format(run.at)}: ${run.caption}';
    return [
      ...widget.opportunity.evidence,
      for (final run in widget.opportunity.runs) dated('Found', run),
      for (final run
          in widget.opportunity.outcome?.runs ?? const <JourneyRun>[])
        dated('Checked', run),
    ];
  }

  Iterable<Widget> get _evidenceLines => [
    for (final evidence in _evidence)
      Text('• $evidence', style: CampaignText.note),
  ];

  Widget get _evidenceToggle => TextButton(
    style: _actionStyle.copyWith(
      foregroundColor: const WidgetStatePropertyAll(EColors.textMuted),
    ),
    onPressed: () => setState(() => _showsEvidence = !_showsEvidence),
    child: Text(
      _showsEvidence ? 'Hide evidence' : 'Evidence (${_evidence.length})',
    ),
  );

  Widget get _dismissAction =>
      _action('Dismiss', () => setState(() => _isDismissing = true));

  void _dismiss() {
    setState(() => _isDismissing = false);
    widget.onDismissSelected(_reason.text.trim());
  }

  Widget _reasonField() => Row(
    children: [
      Expanded(
        child: TextField(
          controller: _reason,
          autofocus: true,
          style: CampaignText.body,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Why (optional)',
          ),
          onSubmitted: (_) => _dismiss(),
        ),
      ),
      ELayout.hSpace.sm,
      _action('Confirm', _dismiss),
      _action('Cancel', () => setState(() => _isDismissing = false)),
    ],
  );

  ButtonStyle get _actionStyle => TextButton.styleFrom(
    visualDensity: VisualDensity.compact,
    textStyle: CampaignText.body,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    minimumSize: const Size(0, 28),
  );

  Widget _action(String label, VoidCallback onSelected) => TextButton(
    style: _actionStyle,
    onPressed: widget.isActing ? null : onSelected,
    child: Text(label),
  );
}
