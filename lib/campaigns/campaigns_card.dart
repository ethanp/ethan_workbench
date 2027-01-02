import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';
import 'campaign_button.dart';
import 'campaign_style.dart';

/// The campaigns on the Factory tab, and where one is made. Read from the home
/// server, so it is there while the Mac does not answer.
class const CampaignsCard({
  super.key,

  /// Null until the service first answers.
  required final List<Campaign>? campaigns,

  /// Why the latest read failed, or null.
  required final Object? loadError,

  /// Null while the repos one could cover are not known.
  required final VoidCallback? onNewSelected,
  required final ValueChanged<Campaign> onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ECard(
    padding: const EdgeInsets.fromLTRB(12, 6, 6, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Campaigns', style: CampaignText.sectionTitle),
            ),
            CampaignButton.link(label: 'New', onPressed: onNewSelected),
          ],
        ),
        if (loadError != null)
          Text(
            campaigns == null
                ? 'Could not read campaigns.'
                : 'Out of date: the last read failed.',
            style: CampaignText.note.copyWith(color: EColors.warning),
          )
        else if (campaigns?.isEmpty == true)
          Text(
            'None. A campaign keeps a list of the best changes for each repo, '
            'on a schedule.',
            style: CampaignText.note,
          ),
        for (final campaign in campaigns ?? const <Campaign>[]) _row(campaign),
      ],
    ),
  );

  Widget _row(Campaign campaign) => InkWell(
    onTap: () => onSelected(campaign),
    child: Padding(
      padding: const EdgeInsets.only(top: 5, bottom: 5, right: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(campaign.name, style: CampaignText.name),
                Text(campaign.caption, style: CampaignText.note),
              ],
            ),
          ),
          ELayout.hSpace.sm,
          Text(
            campaign.updatesLeft > 0
                ? '${campaign.updatesLeft} to update'
                : '${campaign.openWinCount} '
                      '${campaign.openWinCount == 1 ? 'win' : 'wins'}',
            style: CampaignText.note.copyWith(
              color: campaign.openWinCount > 0 || campaign.updatesLeft > 0
                  ? EColors.accentGlow
                  : EColors.textMuted,
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            size: 16,
            color: EColors.textMuted,
          ),
        ],
      ),
    ),
  );
}
