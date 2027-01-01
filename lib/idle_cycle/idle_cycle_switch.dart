import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../campaigns/campaign_style.dart';
import 'idle_cycles_status.dart';

/// The **Improve the factory when idle** switch on the Campaigns card, with why
/// it holds back, and what the past weeks' cycles used and came to. The cycles
/// themselves are campaigns, listed below it.
class const IdleCycleSwitch({
  super.key,
  required final IdleCyclesStatus status,
  required final DateTime now,
  required final ValueChanged<bool> onSwitched,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              'Improve the factory when idle',
              style: CampaignText.name,
            ),
          ),
          Text(status.isOn ? 'On' : 'Off', style: CampaignText.note),
          ELayout.hSpace.sm,
          SizedBox(
            height: 24,
            child: FittedBox(
              child: Switch(value: status.isOn, onChanged: onSwitched),
            ),
          ),
        ],
      ),
      Text(_stateCaption, style: CampaignText.note),
      if (status.accountAt(now) case final account?)
        Text(account, style: CampaignText.note),
      if (status.isPoorValueAt(now))
        Text(
          'Fewer than half improved their figure over four weeks. '
          'Consider turning it off.',
          style: CampaignText.note.copyWith(color: EColors.warning),
        ),
    ],
  );

  String get _stateCaption =>
      status.holdingBack ??
      (status.isOn
          ? 'Ready for the next cycle.'
          : 'Makes one small change a day to an app or the factory, and asks '
                'you before it ships.');
}
