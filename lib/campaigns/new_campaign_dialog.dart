import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';
import 'campaign_style.dart';

/// What the user asked to be investigated.
class const NewCampaign({
  required final String objective,
  required final String app,
  required final bool isFactory,
  required final CampaignLevel level,
});

/// Asks for a campaign's objective and what it is about; null when dismissed.
class const NewCampaignDialog({
  super.key,

  /// The apps to pick from, by the name feedback has them. One that
  /// [neverImprovesItself] is not offered.
  required final List<String> apps,
}) extends StatefulWidget {
  static Future<NewCampaign?> show(
    BuildContext context, {
    required List<String> apps,
  }) => showDialog<NewCampaign>(
    context: context,
    builder: (_) => NewCampaignDialog(apps: apps),
  );

  @override
  State<NewCampaignDialog> createState() => _NewCampaignDialogState();
}

class _NewCampaignDialogState() extends State<NewCampaignDialog> {
  final TextEditingController _objective = TextEditingController();

  late final List<String> _offeredApps = widget.apps
      .whereNot(neverImprovesItself)
      .toList();

  /// Null is the factory.
  late String? _app = _offeredApps.firstOrNull;

  CampaignLevel _chosenLevel = CampaignLevel.observe;

  bool get _canImprove => canImprove(app: _app ?? '', isFactory: _app == null);

  /// What was chosen, where what it is about allows it.
  CampaignLevel get _level =>
      _canImprove ? _chosenLevel : CampaignLevel.observe;

  @override
  void dispose() {
    _objective.dispose();
    super.dispose();
  }

  void _commission() {
    if (_objective.text.trim().isEmpty) return;
    Navigator.pop(
      context,
      NewCampaign(
        objective: _objective.text.trim(),
        app: _app ?? 'workbench',
        isFactory: _app == null,
        level: _level,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('New campaign', style: CampaignText.objective),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _objective,
                autofocus: true,
                minLines: 2,
                maxLines: 5,
                maxLength: 500,
                style: CampaignText.body.copyWith(fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'Make diagnosing a failed deploy effortless',
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
              ),
              ELayout.vSpace.sm,
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final app in [..._offeredApps, null])
                    ChoiceChip(
                      label: Text(app ?? 'the factory'),
                      labelStyle: CampaignText.body,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      selected: _app == app,
                      onSelected: (_) => setState(() => _app = app),
                    ),
                ],
              ),
              ELayout.vSpace.md,
              Wrap(
                spacing: 6,
                children: [
                  for (final level in CampaignLevel.values)
                    ChoiceChip(
                      label: Text(level.said),
                      labelStyle: CampaignText.body,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      selected: _level == level,
                      onSelected: level.isShipping && !_canImprove
                          ? null
                          : (_) => setState(() => _chosenLevel = level),
                    ),
                ],
              ),
              ELayout.vSpace.xs,
              Text(switch (_level) {
                CampaignLevel.observe =>
                  'It investigates and lists what is worth doing. No app '
                      'changes.',
                CampaignLevel.improve =>
                  'It also files what it finds, ships what reverting can '
                      'undo without asking, and checks each result. Design '
                      'choices and irreversible changes wait for you.',
                CampaignLevel.campaign =>
                  'It improves over several rounds: each looks afresh, builds '
                      'the best 3 changes and checks them. It ends when the '
                      'objective is met, nothing more is worth it, or after '
                      '${const CampaignLimits().rounds} rounds or '
                      '${const CampaignLimits().hours} hours of work, with a '
                      'short account. Design choices and irreversible changes '
                      'wait for you.',
              }, style: CampaignText.note),
              Text(
                [
                  "It starts when Claude's limits have room and none of your "
                      'feedback waits.',
                  if (!_canImprove)
                    'Improve and Campaign are only for Workbench and the '
                        'factory: other apps have no journeys to check a change with.',
                ].join(' '),
                style: CampaignText.note,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _objective.text.trim().isEmpty ? null : _commission,
          child: const Text('Start'),
        ),
      ],
    );
  }
}
