import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';
import '../idle_cycle/idle_cycle_switch.dart';
import '../idle_cycle/idle_cycles_status.dart';
import 'campaign_style.dart';

/// The campaigns on the Factory tab, newest first, and where one is started.
/// Read from the home server, so it is there while the Mac does not answer.
class const CampaignsCard({
  super.key,

  /// Null until the service first answers.
  required final List<Campaign>? campaigns,

  /// Why the latest read failed, or null.
  required final Object? loadError,
  required final bool isCompact,

  /// Null while the Mac does not answer, which runs the cycles.
  final IdleCyclesStatus? idleCycles,
  required final ValueChanged<bool> onIdleCyclesSwitched,
  required final DateTime now,
  required final VoidCallback onNewSelected,
  required final ValueChanged<Campaign> onSelected,
}) extends StatefulWidget {
  @override
  State<CampaignsCard> createState() => _CampaignsCardState();
}

class _CampaignsCardState() extends State<CampaignsCard> {
  /// Of those no longer under way, this many show before a press.
  static const _overShown = 3;

  bool _showsAll = false;

  @override
  Widget build(BuildContext context) {
    final List<Campaign> campaigns = widget.campaigns ?? const [];
    final List<Campaign> shown = [];
    int over = 0;
    for (final campaign in campaigns) {
      final bool isOver =
          campaign.state == CampaignState.stopped ||
          (campaign.state == CampaignState.done &&
              campaign.openOpportunities.isEmpty);
      if (!isOver || _showsAll || ++over <= _overShown) shown.add(campaign);
    }
    return ECard(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(),
          if (widget.loadError != null)
            Text(
              widget.campaigns == null
                  ? 'Could not read campaigns.'
                  : 'Out of date: the last read failed.',
              style: CampaignText.note.copyWith(color: EColors.warning),
            )
          else if (widget.campaigns?.isEmpty == true)
            Text(
              'None yet. New takes an objective and finds what is worth doing.',
              style: CampaignText.note,
            ),
          if (widget.idleCycles case final idleCycles?) ...[
            IdleCycleSwitch(
              status: idleCycles,
              now: widget.now,
              onSwitched: widget.onIdleCyclesSwitched,
            ),
            if (shown.isNotEmpty) ELayout.vSpace.sm,
          ],
          for (final campaign in shown) _row(campaign),
          if (shown.length < campaigns.length)
            InkWell(
              onTap: () => setState(() => _showsAll = true),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Text(
                  '${campaigns.length - shown.length} earlier',
                  style: CampaignText.note,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _heading() => Row(
    children: [
      Expanded(child: Text('Campaigns', style: CampaignText.sectionTitle)),
      TextButton(
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          textStyle: CampaignText.name,
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: widget.onNewSelected,
        child: const Text('New'),
      ),
    ],
  );

  /// On a phone the standing goes under the objective, which keeps its width.
  Widget _row(Campaign campaign) {
    final Widget objective = Text(campaign.objective, style: CampaignText.name);
    final int newCount = campaign.account.where((line) => line.isNew).length;
    final Widget standing = Text(
      [campaign.standing, if (newCount > 0) '$newCount new'].join(' · '),
      textAlign: TextAlign.end,
      style: CampaignText.note.copyWith(
        color: newCount > 0 ? EColors.accentGlow : campaign.standingColor,
      ),
    );
    final Widget subject = Text(
      // An idle cycle's objective says already that it is one.
      campaign.isIdleCycle
          ? campaign.appCaption
          : '${campaign.appCaption} · ${campaign.level.said}',
      style: CampaignText.note,
    );
    return InkWell(
      onTap: () => widget.onSelected(campaign),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: widget.isCompact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  objective,
                  Row(
                    children: [
                      Expanded(child: subject),
                      standing,
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: objective),
                  ELayout.hSpace.md,
                  SizedBox(width: 160, child: subject),
                  SizedBox(
                    width: 130,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: standing,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
