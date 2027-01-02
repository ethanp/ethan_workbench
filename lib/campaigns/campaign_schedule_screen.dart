import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';
import '../feedback_service/random_id.dart';
import 'campaign_button.dart';
import 'campaign_requests.dart';
import 'campaign_style.dart';

/// What a campaign asks of each repo, when and of which. Pops with how all
/// campaigns stand once it changed something.
class const CampaignScheduleScreen({
  super.key,
  required final FeedbackService service,
  required final List<String> repos,

  /// Null makes a new one.
  final Campaign? campaign,
}) extends StatefulWidget {
  @override
  State<CampaignScheduleScreen> createState() => _CampaignScheduleScreenState();
}

class _CampaignScheduleScreenState() extends State<CampaignScheduleScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.campaign?.name,
  );
  late final TextEditingController _words = TextEditingController(
    text: widget.campaign?.words,
  );
  late final Set<int> _weekdays = {
    ...widget.campaign?.schedule.weekdays ?? CampaignSchedule.everyDay,
  };
  late int _minuteOfDay = widget.campaign?.schedule.minuteOfDay ?? 6 * 60;
  late bool _isOn = widget.campaign?.isOn ?? true;
  late final Set<String> _leftOutRepos = {...?widget.campaign?.leftOutRepos};
  bool _isActing = false;

  Campaign get _edited => Campaign(
    id: widget.campaign?.id ?? randomId(),
    name: _name.text.trim(),
    words: _words.text.trim(),
    schedule: CampaignSchedule(weekdays: _weekdays, minuteOfDay: _minuteOfDay),
    isOn: _isOn,
    leftOutRepos: _leftOutRepos,
  );

  bool get _canSave =>
      !_isActing &&
      _name.text.trim().isNotEmpty &&
      _words.text.trim().isNotEmpty &&
      _weekdays.isNotEmpty;

  @override
  void dispose() {
    _name.dispose();
    _words.dispose();
    super.dispose();
  }

  Future<void> _act(
    String name,
    Future<CampaignsReading> Function() change,
  ) async {
    setState(() => _isActing = true);
    try {
      final CampaignsReading changed = await change();
      if (mounted) Navigator.pop(context, changed);
    } catch (error, stackTrace) {
      errorBus.add(AppError(name, error, stackTrace));
      if (mounted) setState(() => _isActing = false);
    }
  }

  Future<void> _pickTime() async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _minuteOfDay ~/ 60,
        minute: _minuteOfDay % 60,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _minuteOfDay = picked.hour * 60 + picked.minute);
  }

  Future<void> _delete(Campaign campaign) async {
    final bool isConfirmed = await context.confirm(
      title: 'Delete ${campaign.name}?',
      message:
          'Its lists and their design docs go with it. What you filed from '
          'them stays.',
      actionLabel: 'Delete',
      isDestructive: true,
    );
    if (!isConfirmed || !mounted) return;
    await _act(
      'Delete campaign',
      () => widget.service.deleteCampaign(campaign.id),
    );
  }

  @override
  Widget build(BuildContext context) => EScaffoldShell(
    contentMaxWidth: 640,
    appBar: EAppHeader(
      eyebrow: 'Campaign',
      title: widget.campaign == null ? 'New campaign' : 'Schedule',
      actions: [
        CampaignButton.main(
          label: 'Save',
          onPressed: _canSave
              ? () => unawaited(
                  _act(
                    'Save campaign',
                    () => widget.service.saveCampaign(_edited),
                  ),
                )
              : null,
        ),
      ],
    ),
    body: EPageScrollView(
      selectable: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ..._section('Name', [_field(_name, hint: 'Deep interfaces')]),
          ..._section('What each repo is asked for', [
            _field(_words, hint: 'The 10 biggest wins in …', minLines: 3),
            Text(
              'It changes no code. It keeps a list of at most '
              '${Campaign.maxWins} changes worth making, each with a design '
              'doc, and you file the ones you want.',
              style: CampaignText.note,
            ),
          ]),
          ..._section('When', [
            _switchRow(),
            // All seven on one line, also on the phone.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Row(
                spacing: 5,
                children: [
                  for (final weekday in CampaignSchedule.everyDay)
                    Expanded(child: _dayButton(weekday)),
                ],
              ),
            ),
            CampaignButton.soft(
              label: 'At ${_edited.schedule.timeCaption}',
              onPressed: () => unawaited(_pickTime()),
            ),
            Text(
              'A repo is skipped when nothing was committed since its last '
              "list. Updates wait for room in Claude's limits, and for your own "
              'feedback.',
              style: CampaignText.note,
            ),
          ]),
          ..._section(
            'Repos · ${widget.repos.where((repo) => !_leftOutRepos.contains(repo)).length} of ${widget.repos.length}',
            [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final repo in widget.repos)
                    _chip(
                      repo,
                      isPicked: !_leftOutRepos.contains(repo),
                      onToggled: () => setState(
                        () =>
                            _leftOutRepos.remove(repo) ||
                            _leftOutRepos.add(repo),
                      ),
                    ),
                ],
              ),
              Text(
                'A repo you add later joins by itself.',
                style: CampaignText.note,
              ),
            ],
          ),
          if (widget.campaign case final campaign?) ...[
            const SizedBox(height: 22),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                CampaignButton.soft(
                  label: 'Update the lists now',
                  onPressed: _isActing || campaign.isRunRequested
                      ? null
                      : () => unawaited(
                          _act(
                            'Update lists',
                            () => widget.service.updateListsNow(campaign.id),
                          ),
                        ),
                ),
                CampaignButton.soft(
                  label: 'Delete campaign',
                  onPressed: _isActing
                      ? null
                      : () => unawaited(_delete(campaign)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    ),
  );

  List<Widget> _section(String title, List<Widget> children) => [
    const SizedBox(height: 14),
    Text(title, style: CampaignText.sectionTitle),
    for (final child in children) ...[const SizedBox(height: 7), child],
  ];

  Widget _field(
    TextEditingController controller, {
    required String hint,
    int minLines = 1,
  }) => TextField(
    controller: controller,
    minLines: minLines,
    maxLines: minLines == 1 ? 1 : 10,
    style: CampaignText.reading,
    decoration: InputDecoration(isDense: true, hintText: hint),
    onChanged: (_) => setState(() {}),
  );

  Widget _switchRow() => Row(
    children: [
      Expanded(
        child: Text(
          _isOn ? _edited.schedule.caption : 'Off: its lists stay as they are',
          style: CampaignText.name,
        ),
      ),
      Switch(
        value: _isOn,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        onChanged: (isOn) => setState(() => _isOn = isOn),
      ),
    ],
  );

  Widget _dayButton(int weekday) {
    final bool isPicked = _weekdays.contains(weekday);
    return Semantics(
      button: true,
      selected: isPicked,
      child: Material(
        color: isPicked ? EColors.accentSoft : EColors.surfaceRaised,
        borderRadius: ELayout.borderRadiusSm,
        child: InkWell(
          borderRadius: ELayout.borderRadiusSm,
          onTap: () => setState(
            () => _weekdays.remove(weekday) || _weekdays.add(weekday),
          ),
          child: SizedBox(
            height: 30,
            child: Center(
              child: Text(
                CampaignSchedule.shortDayName(weekday),
                style: CampaignText.body.copyWith(
                  color: isPicked ? EColors.textPrimary : EColors.textMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(
    String label, {
    required bool isPicked,
    required VoidCallback onToggled,
  }) => FilterChip(
    label: Text(label),
    labelStyle: CampaignText.body.copyWith(
      color: isPicked ? EColors.textPrimary : EColors.textMuted,
    ),
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    showCheckmark: false,
    selected: isPicked,
    onSelected: (_) => onToggled(),
  );
}
