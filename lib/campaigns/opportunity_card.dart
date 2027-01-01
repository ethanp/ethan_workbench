import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';
import 'campaign_style.dart';

/// One opportunity: what it makes easier, what it is worth and what it rests
/// on. One already decided shows its title alone.
class const OpportunityCard({
  super.key,
  required final Opportunity opportunity,
  required final bool isActing,
  required final VoidCallback onFileSelected,
  required final VoidCallback onDismissSelected,
  required final ValueChanged<String> onFiledItemSelected,
}) extends StatefulWidget {
  @override
  State<OpportunityCard> createState() => _OpportunityCardState();
}

class _OpportunityCardState() extends State<OpportunityCard> {
  bool _showsEvidence = false;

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
          if (isDecided) _decision() else ..._undecided(),
        ],
      ),
    );
  }

  Widget _decision() {
    final String? filedItemId = widget.opportunity.filedItemId;
    if (filedItemId == null) {
      return Text('Dismissed', style: CampaignText.note);
    }
    return InkWell(
      onTap: () => widget.onFiledItemSelected(filedItemId),
      child: Text(
        'Filed as feedback ›',
        style: CampaignText.note.copyWith(color: EColors.accentGlow),
      ),
    );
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
      if (_showsEvidence)
        for (final evidence in opportunity.evidence)
          Text('• $evidence', style: CampaignText.note),
      Wrap(
        spacing: 4,
        children: [
          if (opportunity.kind != OpportunityKind.notWorthDoing) ...[
            _action('File it', widget.onFileSelected),
            _action('Dismiss', widget.onDismissSelected),
          ],
          if (opportunity.evidence.isNotEmpty)
            TextButton(
              style: _actionStyle.copyWith(
                foregroundColor: const WidgetStatePropertyAll(
                  EColors.textMuted,
                ),
              ),
              onPressed: () => setState(() => _showsEvidence = !_showsEvidence),
              child: Text(
                _showsEvidence
                    ? 'Hide evidence'
                    : 'Evidence (${opportunity.evidence.length})',
              ),
            ),
        ],
      ),
    ];
  }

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
