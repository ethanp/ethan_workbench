import 'dart:async';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/received_feedback_feed.dart';
import '../feedback_service/campaign.dart';
import '../feedback_service/random_id.dart';
import 'campaign_button.dart';
import 'campaign_requests.dart';
import 'campaign_schedule_screen.dart';
import 'campaign_style.dart';
import 'repo_tile.dart';
import 'win_design_screen.dart';
import 'win_row.dart';

const _log = ELogger('CampaignScreen');

/// One campaign: a page for each repo with its biggest wins, to read, pick and
/// file.
class const CampaignScreen({
  super.key,
  required final String campaignId,

  /// As last read, shown until this screen has read them itself.
  required final CampaignsReading opened,
  required final ReceivedFeedbackFeed feed,
  required final Map<String, Uint8List?> iconsByRepo,

  /// Opens the page of a piece of feedback over this one.
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatefulWidget {
  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

/// What the user is about to file from one repo's list.
class _Draft() {
  /// Ids of wins.
  final Set<String> picked = {};
  final TextEditingController words = TextEditingController();
}

class _CampaignScreenState() extends State<CampaignScreen> {
  /// From here on, the repos stand in a column beside the page.
  static const _repoColumnFrom = 760.0;
  static const _stripTileWidth = 45.0;

  late CampaignsReading _reading = widget.opened;
  final Map<String, _Draft> _draftsByRepo = {};
  final PageController _pages = PageController();
  final ScrollController _strip = ScrollController();

  /// Null for the first one.
  String? _selectedRepo;
  bool _isActing = false;

  /// How the feed last had this campaign's updates and what was filed from it.
  String? _itemsSeen;

  FeedbackService get _service => widget.feed.service;

  /// Null once it was deleted.
  Campaign? get _campaign => _reading.campaigns
      .where((each) => each.id == widget.campaignId)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    widget.feed.addListener(_followItems);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.feed.removeListener(_followItems);
    for (final draft in _draftsByRepo.values) {
      draft.words.dispose();
    }
    _pages.dispose();
    _strip.dispose();
    super.dispose();
  }

  void _followItems() {
    final Set<String> filedIds = {
      for (final list in _campaign?.lists ?? const <RepoWins>[])
        for (final win in list.filed) win.filedItemId!,
    };
    final String seen = [
      for (final item in widget.feed.received ?? const [])
        if (item.isCampaignUpdate || filedIds.contains(item.id))
          '${item.id} ${item.status}',
    ].join();
    if (seen == _itemsSeen) return;
    _itemsSeen = seen;
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      _show(await _service.fetchCampaigns());
    } catch (error, stackTrace) {
      // What was read before stays, with when each list was updated.
      _log.warn('Could not read the campaign', error, stackTrace);
    }
  }

  void _show(CampaignsReading reading) {
    if (!mounted) return;
    setState(() {
      _reading = reading;
      for (final list in _campaign?.lists ?? const <RepoWins>[]) {
        final Set<String> openIds = {for (final win in list.open) win.id};
        _draftsByRepo[list.repo]?.picked.retainAll(openIds);
      }
    });
  }

  Future<bool> _act(
    String name,
    Future<CampaignsReading> Function() change,
  ) async {
    setState(() => _isActing = true);
    try {
      _show(await change());
      return true;
    } catch (error, stackTrace) {
      errorBus.add(AppError(name, error, stackTrace));
      unawaited(_load());
      return false;
    } finally {
      if (mounted) setState(() => _isActing = false);
    }
  }

  Future<bool> _file(
    String repo,
    List<String> winIds, {
    required String words,
    bool isOne = true,
  }) async {
    final bool isFiled = await _act(
      'File wins',
      () => _service.fileWins(
        widget.campaignId,
        requestId: randomId(),
        repo: repo,
        winIds: winIds,
        words: words,
        isOne: isOne,
      ),
    );
    if (isFiled) unawaited(widget.feed.refresh());
    return isFiled;
  }

  /// What is picked and said on the page of [list].
  Future<void> _fileDraft(RepoWins list, {required bool isOne}) async {
    final _Draft draft = _draftOf(list.repo);
    final bool isFiled = await _file(
      list.repo,
      [
        for (final win in list.open)
          if (draft.picked.contains(win.id)) win.id,
      ],
      words: draft.words.text.trim(),
      isOne: isOne,
    );
    if (!isFiled || !mounted) return;
    setState(() {
      draft.picked.clear();
      draft.words.clear();
    });
  }

  Future<void> _openDesign(String repo, Win win) async {
    final WinDecision? decision = await Navigator.of(context).push(
      MaterialPageRoute<WinDecision>(
        builder: (_) => WinDesignScreen(
          service: _service,
          campaignId: widget.campaignId,
          repo: repo,
          win: win,
          onFeedbackSelected: widget.onFeedbackSelected,
        ),
      ),
    );
    if (!mounted) return;
    switch (decision) {
      case FileWin(:final words):
        await _file(repo, [win.id], words: words);
      case TakeWinOff(:final words):
        await _act(
          'Take win off',
          () => _service.takeWinOff(widget.campaignId, win.id, reason: words),
        );
      case null:
    }
  }

  Future<void> _openSchedule(Campaign campaign) async {
    final CampaignsReading? changed = await Navigator.of(context).push(
      MaterialPageRoute<CampaignsReading>(
        builder: (_) => CampaignScheduleScreen(
          service: _service,
          repos: _reading.repos,
          campaign: campaign,
        ),
      ),
    );
    if (changed == null || !mounted) return;
    _show(changed);
    if (_campaign == null) Navigator.pop(context);
  }

  _Draft _draftOf(String repo) => _draftsByRepo[repo] ??= _Draft();

  int _selectedIndex(Campaign campaign) {
    final int index = campaign.lists.indexWhere(
      (list) => list.repo == _selectedRepo,
    );
    return index < 0 ? 0 : index;
  }

  void _selectRepo(Campaign campaign, int index) {
    setState(() => _selectedRepo = campaign.lists[index].repo);
    if (_pages.hasClients && _pages.page?.round() != index) {
      _pages.jumpToPage(index);
    }
    if (!_strip.hasClients) return;
    final double viewport = _strip.position.viewportDimension;
    _strip.jumpTo(
      (_stripTileWidth * (index + .5) - viewport / 2).clamp(
        0,
        _strip.position.maxScrollExtent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Campaign? campaign = _campaign;
    return EScaffoldShell(
      contentMaxWidth: 1000,
      appBar: EAppHeader(eyebrow: 'Campaign', title: campaign?.name ?? ''),
      body: campaign == null
          ? const SizedBox.shrink()
          : LayoutBuilder(
              builder: (context, constraints) => _pagesOf(
                campaign,
                hasRepoColumn: constraints.maxWidth >= _repoColumnFrom,
              ),
            ),
    );
  }

  Widget _pagesOf(Campaign campaign, {required bool hasRepoColumn}) {
    if (campaign.lists.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _scheduleLine(campaign),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              _reading.repos.isEmpty
                  ? 'The Mac has not said yet which repos there are.'
                  : 'No repo is picked. Press Schedule to pick some.',
              style: CampaignText.body,
            ),
          ),
        ],
      );
    }
    final int selected = _selectedIndex(campaign);
    final RepoWins list = campaign.lists[selected];
    if (hasRepoColumn) {
      return Column(
        children: [
          _scheduleLine(campaign),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 210, child: _repoColumn(campaign, selected)),
                const VerticalDivider(width: 1, color: EColors.border),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: _page(campaign, selected)),
                      _filingBar(list),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        _scheduleLine(campaign),
        _repoStrip(campaign, selected),
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: campaign.lists.length,
            onPageChanged: (index) => _selectRepo(campaign, index),
            itemBuilder: (_, index) => _page(campaign, index),
          ),
        ),
        _filingBar(list),
      ],
    );
  }

  Widget _scheduleLine(Campaign campaign) {
    final String? waiting = campaign.isRunRequested
        ? 'The Mac starts an update within a minute'
        : campaign.updatesLeft == 0
        ? null
        : '${campaign.updatesLeft} to update'
              '${campaign.holdReason == null ? '' : ' · ${campaign.holdReason}'}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 10, 2),
      child: Row(
        children: [
          Icon(
            campaign.isOn
                ? Icons.event_repeat_rounded
                : Icons.event_busy_rounded,
            size: 16,
            color: EColors.textMuted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(campaign.caption, style: CampaignText.note),
                if (waiting != null)
                  Text(
                    waiting,
                    style: CampaignText.note.copyWith(
                      color: EColors.accentGlow,
                    ),
                  ),
              ],
            ),
          ),
          CampaignButton.link(
            label: 'Schedule ›',
            onPressed: () => unawaited(_openSchedule(campaign)),
          ),
        ],
      ),
    );
  }

  Widget _repoStrip(Campaign campaign, int selected) => SizedBox(
    height: 46,
    child: ListView.builder(
      controller: _strip,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      itemExtent: _stripTileWidth,
      itemCount: campaign.lists.length,
      itemBuilder: (_, index) {
        final RepoWins list = campaign.lists[index];
        final Color color = index == selected
            ? EColors.accentGlow
            : Colors.transparent;
        return Semantics(
          button: true,
          selected: index == selected,
          label: '${list.repo}, ${list.open.length} wins',
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey('repo ${list.repo}'),
            onTap: () => _selectRepo(campaign, index),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              padding: const EdgeInsets.only(top: 3),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(width: 2.5, color: color)),
              ),
              child: Column(
                children: [
                  RepoTile(
                    repo: list.repo,
                    iconPngBytes: widget.iconsByRepo[list.repo],
                  ),
                  Text(
                    list.updatedAt == null ? '–' : '${list.open.length}',
                    style: CampaignText.note.copyWith(
                      height: 1.2,
                      color: index == selected ? EColors.accentGlow : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _repoColumn(Campaign campaign, int selected) => ListView(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
    children: [
      for (final (int index, RepoWins list) in campaign.lists.indexed)
        InkWell(
          key: ValueKey('repo ${list.repo}'),
          borderRadius: ELayout.borderRadiusSm,
          onTap: () => _selectRepo(campaign, index),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: index == selected ? EColors.accentSoft : null,
              borderRadius: ELayout.borderRadiusSm,
            ),
            child: Row(
              children: [
                RepoTile(
                  repo: list.repo,
                  iconPngBytes: widget.iconsByRepo[list.repo],
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(list.repo, style: CampaignText.body)),
                Text(
                  list.updatedAt == null ? '–' : '${list.open.length}',
                  style: CampaignText.note,
                ),
              ],
            ),
          ),
        ),
    ],
  );

  static String _said(DateTime time) {
    final DateTime now = clock.now();
    final bool isToday =
        time.year == now.year && time.month == now.month && time.day == now.day;
    return DateFormat(isToday ? 'H:mm' : 'MMM d').format(time);
  }

  Widget _page(Campaign campaign, int index) {
    final RepoWins list = campaign.lists[index];
    final _Draft draft = _draftOf(list.repo);
    final String standing = [
      if (list.updatedAt case final updatedAt?) ...[
        '${list.open.length} ${list.open.length == 1 ? 'win' : 'wins'}',
        'updated ${_said(updatedAt)}',
      ] else
        'no list yet',
      if (list.update case final update?) update.said,
    ].join(' · ');
    return EPullToRefresh(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 10, 16),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(list.repo, style: CampaignText.pageTitle),
                const SizedBox(width: 8),
                Expanded(child: Text(standing, style: CampaignText.note)),
                Text(
                  'Repo ${index + 1} of ${campaign.lists.length}',
                  style: CampaignText.note,
                ),
              ],
            ),
          ),
          if (list.problem case final problem?)
            Text(
              '$problem, so the list is as it was. The next update tries again.',
              style: CampaignText.note.copyWith(color: EColors.warning),
            ),
          const SizedBox(height: 3),
          if (list.open.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                list.updatedAt != null
                    ? 'Nothing here is worth doing now.'
                    : list.update == null
                    ? 'Its first list comes with the next update.'
                    : 'Its first list shows here when the update is done.',
                style: CampaignText.body,
              ),
            ),
          for (final (int position, Win win) in list.open.indexed)
            WinRow(
              win: win,
              number: position + 1,
              isPicked: draft.picked.contains(win.id),
              onPickToggled: () => setState(
                () => draft.picked.remove(win.id) || draft.picked.add(win.id),
              ),
              onOpened: () => unawaited(_openDesign(list.repo, win)),
              onFiled: _isActing
                  ? null
                  : () => unawaited(_file(list.repo, [win.id], words: '')),
            ),
          if (list.filed.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Filed from here', style: CampaignText.sectionTitle),
            for (final win in list.filed)
              FiledWinRow(
                win: win,
                onOpened: () => unawaited(_openDesign(list.repo, win)),
                onFeedbackSelected: () =>
                    widget.onFeedbackSelected(win.filedItemId!),
              ),
          ],
        ],
      ),
    );
  }

  /// `2 and 8`, by their numbers on the list.
  static String _numbersOf(RepoWins list, Set<String> picked) {
    final List<int> numbers = [
      for (final (int index, Win win) in list.open.indexed)
        if (picked.contains(win.id)) index + 1,
    ];
    return numbers.length < 2
        ? numbers.join()
        : '${numbers.take(numbers.length - 1).join(', ')} and ${numbers.last}';
  }

  /// Files what is picked on [list], or what the words say of it.
  Widget _filingBar(RepoWins list) {
    if (list.open.isEmpty) return const SizedBox.shrink();
    final _Draft draft = _draftOf(list.repo);
    final int picked = draft.picked.length;
    final bool hasWords = draft.words.text.trim().isNotEmpty;
    VoidCallback? filing({required bool isOne}) =>
        _isActing ? null : () => unawaited(_fileDraft(list, isOne: isOne));
    return Container(
      decoration: const BoxDecoration(
        color: EColors.backgroundLift,
        border: Border(top: BorderSide(color: EColors.borderStrong)),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        9,
        16,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (picked > 0 || hasWords)
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(
                    picked == 0
                        ? 'Your words, with the list'
                        : '${_numbersOf(list, draft.picked)} picked',
                    style: CampaignText.name,
                  ),
                ),
                if (picked > 1)
                  CampaignButton.soft(
                    label: 'File $picked items',
                    onPressed: filing(isOne: false),
                  ),
                CampaignButton.main(
                  label: picked > 1 ? 'File as one' : 'File it',
                  onPressed: filing(isOne: true),
                ),
              ],
            ),
          TextField(
            key: ValueKey('words ${list.repo}'),
            controller: draft.words,
            minLines: 1,
            maxLines: 4,
            style: CampaignText.reading,
            decoration: InputDecoration(
              isDense: true,
              hintText: picked == 0
                  ? 'Say what to file, such as "1 to 3 as one"'
                  : 'Add words, if you like',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }
}
