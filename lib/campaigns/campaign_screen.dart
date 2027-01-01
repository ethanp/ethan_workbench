import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/received_feedback_feed.dart';
import '../feedback_service/campaign.dart';
import 'campaign_account_card.dart';
import 'campaign_requests.dart';
import 'campaign_style.dart';
import 'opportunity_card.dart';

const _log = ELogger('CampaignScreen');

/// One campaign: where it stands, what it found and what to do about each.
class const CampaignScreen({
  super.key,
  required final String campaignId,
  required final ReceivedFeedbackFeed feed,

  /// Opens the page of a piece of feedback over this one.
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatefulWidget {
  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState() extends State<CampaignScreen> {
  final TextEditingController _note = TextEditingController();
  Campaign? _campaign;
  Object? _loadError;
  bool _isActing = false;

  /// The account lines that were new when this page was opened or came since.
  /// Kept here, as the service no longer calls them new once they are seen.
  final Set<String> _newLines = {};

  /// Whether the service knows that the account as shown was seen.
  bool _isSeenNoted = false;

  final Map<String, GlobalKey> _opportunityKeys = {};

  /// How the feed last had its steps: the campaign is read again only when
  /// that moves.
  String? _stepsSeen;

  FeedbackService get _service => widget.feed.service;

  @override
  void initState() {
    super.initState();
    widget.feed.addListener(_followSteps);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.feed.removeListener(_followSteps);
    _note.dispose();
    super.dispose();
  }

  void _followSteps() {
    final String seen = [
      for (final step in widget.feed.received ?? const [])
        if (step.campaignId == widget.campaignId)
          '${step.id} ${step.status} ${step.progress?.updatedAt}',
    ].join();
    if (seen == _stepsSeen) return;
    _stepsSeen = seen;
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final Campaign campaign = await _service.fetchCampaign(widget.campaignId);
      if (!mounted) return;
      setState(() {
        _campaign = campaign;
        _loadError = null;
      });
      await _noteSeen(campaign);
    } catch (error, stackTrace) {
      _log.warn('Could not read the campaign', error, stackTrace);
      if (mounted) setState(() => _loadError = error);
    }
  }

  Future<void> _noteSeen(Campaign campaign) async {
    final Iterable<String> newLines = [
      for (final line in campaign.account)
        if (line.isNew) line.text,
    ];
    if (campaign.level != CampaignLevel.campaign ||
        _isSeenNoted && newLines.isEmpty) {
      return;
    }
    setState(() => _newLines.addAll(newLines));
    try {
      await _service.markCampaignSeen(campaign.id);
      _isSeenNoted = true;
    } catch (error, stackTrace) {
      // They read as new once more on the next visit.
      _log.warn('Could not note the campaign as seen', error, stackTrace);
    }
  }

  void _scrollToOpportunity(String opportunityId) {
    final BuildContext? card = _opportunityKeys[opportunityId]?.currentContext;
    if (card == null) return;
    unawaited(
      Scrollable.ensureVisible(
        card,
        // Clear of the header, with what comes before it still in sight.
        alignment: 0.3,
        duration: const Duration(milliseconds: 200),
      ),
    );
  }

  Future<void> _act(String name, Future<void> Function() action) async {
    setState(() => _isActing = true);
    try {
      await action();
    } catch (error, stackTrace) {
      errorBus.add(AppError(name, error, stackTrace));
    }
    await _load();
    if (mounted) setState(() => _isActing = false);
  }

  Future<void> _stop(Campaign campaign) async {
    final bool isConfirmed = await context.confirm(
      title: 'Stop this campaign?',
      message:
          'Its sessions end and it cannot be started again. What it has found '
          'and shipped stays.',
      actionLabel: 'Stop',
      isDestructive: true,
    );
    if (!isConfirmed || !mounted) return;
    await _act('Stop campaign', () => _service.stopCampaign(campaign.id));
  }

  Future<void> _revert(Campaign campaign, Opportunity opportunity) async {
    final bool isConfirmed = await context.confirm(
      title: 'Revert this change?',
      message:
          'Files feedback to revert the commits that shipped "${opportunity.title}".',
      actionLabel: 'Revert',
      isDestructive: true,
    );
    if (!isConfirmed || !mounted) return;
    await _act(
      'Revert change',
      () => _service.revertOpportunity(campaign.id, opportunity.id),
    );
  }

  Future<void> _redirect(Campaign campaign) async {
    final String note = _note.text.trim();
    if (note.isEmpty) return;
    await _act('Redirect campaign', () async {
      await _service.redirectCampaign(campaign.id, note);
      _note.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: 760,
      appBar: const EAppHeader(eyebrow: 'Factory', title: 'Campaign'),
      body: _body(),
    );
  }

  Widget _body() {
    final Campaign? campaign = _campaign;
    if (campaign == null) {
      if (_loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: TextButton.icon(
          onPressed: () => unawaited(_load()),
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Could not read the campaign. Try again'),
        ),
      );
    }
    return EPullToRefresh(
      onRefresh: _load,
      child: EPageScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._heading(campaign),
            if (campaign.level == CampaignLevel.campaign) ...[
              ELayout.vSpace.md,
              CampaignAccountCard(
                campaign: campaign,
                newLines: _newLines,
                isActing: _isActing,
                onLimitsRaised: (limits) => unawaited(
                  _act(
                    'Raise campaign limits',
                    () => _service.limitCampaign(campaign.id, limits),
                  ),
                ),
                onOpportunitySelected: _scrollToOpportunity,
              ),
            ],
            ..._found(campaign),
            if (campaign.state != CampaignState.stopped) ...[
              ELayout.vSpace.md,
              _redirectField(campaign),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _heading(Campaign campaign) {
    final int opportunityCount = campaign.opportunities
        .where((each) => each.kind != OpportunityKind.notWorthDoing)
        .length;
    final String status = switch (campaign.state) {
      CampaignState.done when campaign.ending != null =>
        'Done: ${campaign.standing}',
      CampaignState.done when opportunityCount == 0 =>
        'Done: nothing worth changing',
      CampaignState.done =>
        'Done: $opportunityCount '
            '${opportunityCount == 1 ? 'opportunity' : 'opportunities'}',
      _ => campaign.standing.capitalize,
    };
    return [
      Text(campaign.objective, style: CampaignText.objective),
      Text(
        [
          campaign.appCaption,
          campaign.isIdleCycle ? 'Idle cycle' : campaign.level.said,
          if (campaign.rounds > 1 && campaign.level != CampaignLevel.campaign)
            'round ${campaign.rounds}',
          // The account of a campaign of rounds says it.
          if (campaign.tokens > 0 && campaign.level != CampaignLevel.campaign)
            '${NumberFormat.compact(locale: 'en_US').format(campaign.tokens)} '
                'tokens',
        ].join(' · '),
        style: CampaignText.note,
      ),
      ELayout.vSpace.sm,
      Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            status,
            style: CampaignText.name.copyWith(color: campaign.standingColor),
          ),
          if (campaign.state == CampaignState.running)
            _button(
              'Pause',
              () => _act(
                'Pause campaign',
                () => _service.pauseCampaign(campaign.id),
              ),
            ),
          if (campaign.state == CampaignState.paused)
            _button(
              'Resume',
              () => _act(
                'Resume campaign',
                () => _service.resumeCampaign(campaign.id),
              ),
            ),
          if (campaign.state == CampaignState.running ||
              campaign.state == CampaignState.paused)
            _button('Stop', () => _stop(campaign)),
          _button(
            'Session ›',
            () async => widget.onFeedbackSelected(campaign.itemId),
          ),
        ],
      ),
      if (campaign.holdReason case final reason?) ...[
        ELayout.vSpace.xs,
        Text(reason, style: CampaignText.note),
      ],
      if (_loadError != null)
        Text(
          'Out of date: the last read failed',
          style: CampaignText.note.copyWith(color: EColors.warning),
        ),
    ];
  }

  Widget _button(String label, Future<void> Function() action) =>
      OutlinedButton(
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          textStyle: CampaignText.body,
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        onPressed: _isActing ? null : () => unawaited(action()),
        child: Text(label),
      );

  List<Widget> _found(Campaign campaign) => [
    for (final (kind, title) in const [
      (OpportunityKind.designQuestion, 'Design questions'),
      (OpportunityKind.fix, 'Smaller'),
      (OpportunityKind.notWorthDoing, 'Not worth doing'),
    ])
      if (campaign.opportunities.any((each) => each.kind == kind)) ...[
        ELayout.vSpace.md,
        Text(title, style: CampaignText.sectionTitle),
        for (final opportunity in campaign.opportunities)
          if (opportunity.kind == kind) ...[
            ELayout.vSpace.sm,
            OpportunityCard(
              key: _opportunityKeys.putIfAbsent(opportunity.id, GlobalKey.new),
              opportunity: opportunity,
              isActing: _isActing,
              // One that ships changes files by itself until it is done.
              onFileSelected:
                  campaign.level.isShipping &&
                      campaign.state != CampaignState.done
                  ? null
                  : () => unawaited(
                      _act(
                        'File opportunity',
                        () => _service.fileOpportunity(
                          campaign.id,
                          opportunity.id,
                        ),
                      ),
                    ),
              onDismissSelected: (reason) => unawaited(
                _act(
                  'Dismiss opportunity',
                  () => _service.dismissOpportunity(
                    campaign.id,
                    opportunity.id,
                    reason: reason,
                  ),
                ),
              ),
              onRevertSelected: () => unawaited(_revert(campaign, opportunity)),
              onFiledItemSelected: widget.onFeedbackSelected,
            ),
          ],
      ],
    if (campaign.learned.isNotEmpty) ...[
      ELayout.vSpace.md,
      Text(campaign.learned, style: CampaignText.note),
    ],
  ];

  Widget _redirectField(Campaign campaign) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        child: TextField(
          controller: _note,
          minLines: 1,
          maxLines: 4,
          style: CampaignText.body,
          decoration: InputDecoration(
            isDense: true,
            hintText: campaign.state == CampaignState.done
                ? 'Redirect: starts another round'
                : campaign.level == CampaignLevel.campaign
                ? 'Redirect: the next step reads it'
                : 'Redirect: the investigation reads it',
          ),
          onSubmitted: (_) => unawaited(_redirect(campaign)),
        ),
      ),
      ELayout.hSpace.sm,
      _button('Send', () => _redirect(campaign)),
    ],
  );
}
