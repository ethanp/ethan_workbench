import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';
import 'campaign_style.dart';

/// What came of a campaign, in a few lines: what was measured apart from what
/// was judged, what was left and what waits for the user; and how far it may
/// still go.
class const CampaignAccountCard({
  super.key,
  required final Campaign campaign,

  /// The text of each line that came since the campaign was last opened.
  required final Set<String> newLines,
  required final bool isActing,
  required final ValueChanged<CampaignLimits> onLimitsRaised,

  /// A line was pressed whose evidence is with this opportunity.
  required final ValueChanged<String> onOpportunitySelected,
}) extends StatelessWidget {
  /// Narrower than this, a line's name stands over its text.
  static const _narrowestBeside = 440.0;
  static const _nameWidth = 96.0;
  static const _moreHours = 4;

  @override
  Widget build(BuildContext context) => ECard(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
    child: LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_totals, style: CampaignText.name),
          for (final line in campaign.account)
            _line(line, isBeside: constraints.maxWidth >= _narrowestBeside),
          if (campaign.state != CampaignState.stopped) _limits(),
        ],
      ),
    ),
  );

  String get _totals {
    String counted(int count, String noun) =>
        '$count $noun${count == 1 ? '' : 's'}';
    return [
      counted(campaign.rounds, 'round'),
      '${counted(campaign.shippedCount, 'change')} shipped',
      '${NumberFormat.compact(locale: 'en_US').format(campaign.tokens)} tokens',
      '$_hoursWorked h',
    ].join(', ');
  }

  String get _hoursWorked =>
      NumberFormat('0.#').format(campaign.timeWorked.inMinutes / 60);

  Widget _line(AccountLine line, {required bool isBeside}) {
    final String? opportunityId = line.opportunityId;
    final Widget name = Text.rich(
      TextSpan(
        text: line.kind.said,
        children: [
          if (newLines.contains(line.text))
            TextSpan(
              text: '  new',
              style: CampaignText.note.copyWith(color: EColors.accentGlow),
            ),
        ],
      ),
      style: CampaignText.note.copyWith(color: line.kind.color),
    );
    final Widget text = Text(
      opportunityId == null ? line.text : '${line.text} ›',
      style: CampaignText.body,
    );
    return InkWell(
      onTap: opportunityId == null
          ? null
          : () => onOpportunitySelected(opportunityId),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: isBeside
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  SizedBox(width: _nameWidth, child: name),
                  ELayout.hSpace.sm,
                  Expanded(child: text),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [name, text],
              ),
      ),
    );
  }

  Widget _limits() {
    final CampaignLimits limits = campaign.limits;
    return Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'At most ${limits.rounds} rounds and ${limits.hours} h of work',
          style: CampaignText.note,
        ),
        // Together, so that a narrow card moves both under the limits.
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _raise(
              'One more round',
              CampaignLimits(
                // A note can have started a round beyond the limit.
                rounds: max(limits.rounds, campaign.rounds) + 1,
                hours: limits.hours,
              ),
            ),
            _raise(
              '$_moreHours more hours',
              CampaignLimits(
                rounds: limits.rounds,
                hours: limits.hours + _moreHours,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _raise(String label, CampaignLimits raised) => TextButton(
    style: TextButton.styleFrom(
      visualDensity: VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: CampaignText.body,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      minimumSize: const Size(0, 28),
    ),
    onPressed: isActing ? null : () => onLimitsRaised(raised),
    child: Text(label),
  );
}

extension on AccountLineKind {
  Color get color => switch (this) {
    AccountLineKind.met || AccountLineKind.measured => EColors.success,
    AccountLineKind.didNotWork ||
    AccountLineKind.waitsForUser => EColors.warning,
    _ => EColors.textMuted,
  };
}
