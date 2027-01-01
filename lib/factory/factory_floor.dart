import 'dart:math';

import 'package:collection/collection.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'bay_hold.dart';
import 'factory_change_cards.dart';
import 'factory_pipeline.dart';
import 'factory_report.dart';
import 'factory_style.dart';

/// The pipeline as bays up front: what waits for the user, a tile per session
/// bay with what Claude is doing in it, and under them the short belt of what
/// the factory lands and installs without a session.
class const FactoryFloor({
  super.key,
  required final FactoryPipeline pipeline,
  required final FactoryReport report,

  /// A narrow screen: the bays and the belt stack as rows down it.
  required final bool isCompact,
  required final VoidCallback onDeploysSelected,

  /// Called with the item whose page a press asks for.
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatelessWidget {
  static const _gap = 10.0;
  static const _narrowestTile = 210.0;

  @override
  Widget build(BuildContext context) {
    final List<PipelineCard> ownSessions = [
      for (final stage in [
        PipelineStage.working,
        PipelineStage.waitingToTest,
        PipelineStage.testing,
      ])
        ...pipeline.cardsAt(stage).where((card) => card.bay == null),
    ];
    final PipelineCard? nextInLine = _nextInLine;
    final List<PipelineCard> restOfLine = [
      ...pipeline
          .cardsAt(PipelineStage.waiting)
          .where((card) => !identical(card, nextInLine)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _gap,
      children: [
        for (final card in pipeline.yourCards) _open(card, NeedsYouBanner.new),
        _sessionsHeading(),
        if (isCompact) ..._bayRows(nextInLine) else _bayTiles(nextInLine),
        if (ownSessions.isNotEmpty) ...[
          Text('Your sessions', style: FactoryText.sectionTitle),
          for (final card in ownSessions) _open(card, BeltRow.new),
        ],
        if (restOfLine.isNotEmpty) ...[
          Text('In line', style: FactoryText.sectionTitle),
          for (final card in restOfLine) _open(card, BeltRow.new),
        ],
        _factoryHeading(),
        if (isCompact) ..._beltRows() else _belt(),
      ],
    );
  }

  /// A card of [build] that opens the page of its leading item, and of each
  /// other item from its title. With no feedback behind it, a deploy opens the
  /// queue and your own session nothing.
  Widget _open(
    PipelineCard card,
    Widget Function({
      Key? key,
      required PipelineCard card,
      required DateTime readAt,
      required VoidCallback? onActivated,
      required ValueChanged<String> onFeedbackSelected,
    })
    build,
  ) => build(
    card: card,
    readAt: pipeline.readAt,
    onActivated: _activationOf(card),
    onFeedbackSelected: onFeedbackSelected,
  );

  VoidCallback? _activationOf(PipelineCard card) {
    if (card.feedbackIds.isNotEmpty) {
      return () => onFeedbackSelected(card.feedbackIds.first);
    }
    return card.stage == PipelineStage.deploying ? onDeploysSelected : null;
  }

  /// What a free bay takes next; null while nothing can start.
  PipelineCard? get _nextInLine {
    if (report.isPaused || report.holdReason != null) return null;
    if (pipeline.bayCount >=
        report.feedbackSessionLimit - pipeline.bayHolds.length) {
      return null;
    }
    return pipeline
        .cardsAt(PipelineStage.waiting)
        .where((card) => card.queuePosition >= 0)
        .firstOrNull;
  }

  Widget _sessionsHeading() {
    final int waitingRuns = report.testRuns
        .where((testRun) => testRun.isWaiting)
        .length;
    return Tooltip(
      message:
          'A session holds a bay until it ships, asks you something or stops. '
          'New work starts while fewer than ${report.feedbackSessionLimit} '
          'are in use; a running release train and a busy deploy queue each '
          'count as one. What you answer and urgent items go on at once. '
          'One session can hold several changes.',
      child: Text(
        [
          'Sessions · ${pipeline.bayCount} of ${report.feedbackSessionLimit} '
              'bays',
          '${report.takenTestSlotCount} of ${report.testSlotCount} test slots',
          if (waitingRuns > 0) '$waitingRuns waiting',
        ].join(' · '),
        style: FactoryText.sectionTitle.copyWith(
          color: PipelineStage.working.color,
        ),
      ),
    );
  }

  /// A session can go on past the limit once you answer it.
  int get _shownBayCount => max(report.feedbackSessionLimit, pipeline.bayCount);

  PipelineCard? _cardInBay(int bay) =>
      pipeline.cards.where((card) => card.bay == bay).firstOrNull;

  /// What keeps the free [bay] from new work, or null. The last bays are held,
  /// so that the first free one still shows what it takes next.
  BayHold? _holdOn(int bay) =>
      pipeline.bayHolds.elementAtOrNull(report.feedbackSessionLimit - bay);

  Widget _bayTiles(PipelineCard? nextInLine) {
    final int firstFreeBay = pipeline.bayCount + 1;
    return LayoutBuilder(
      builder: (context, constraints) {
        final int perRow = min(
          _shownBayCount,
          max(1, (constraints.maxWidth + _gap) ~/ (_narrowestTile + _gap)),
        );
        return Column(
          spacing: _gap,
          children: [
            for (var first = 1; first <= _shownBayCount; first += perRow)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: _gap,
                  children: [
                    for (var bay = first; bay < first + perRow; bay++)
                      Expanded(
                        child: bay > _shownBayCount
                            ? const SizedBox()
                            : switch (_cardInBay(bay)) {
                                final PipelineCard card => _open(
                                  card,
                                  BayTile.new,
                                ),
                                null => _freeBayTile(
                                  bay,
                                  bay == firstFreeBay ? nextInLine : null,
                                ),
                              },
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _freeBayTile(int bay, PipelineCard? nextInLine) {
    return FactoryGhost(
      minHeight: BayTile.minHeight,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: ELayout.spaceSm,
        children: [
          Text(
            'Bay $bay · ${_holdOn(bay)?.caption ?? 'free'}',
            textAlign: TextAlign.center,
            style: FactoryText.sectionTitle,
          ),
          if (nextInLine != null) ...[
            Text('Takes the next in line', style: FactoryText.note),
            _open(nextInLine, ChangeCard.new),
          ],
        ],
      ),
    );
  }

  List<Widget> _bayRows(PipelineCard? nextInLine) {
    final List<int> freeBays = [
      for (var bay = 1; bay <= _shownBayCount; bay++)
        if (_cardInBay(bay) == null) bay,
    ];
    final List<int> openBays = [
      for (final bay in freeBays)
        if (_holdOn(bay) == null) bay,
    ];
    return [
      for (var bay = 1; bay <= _shownBayCount; bay++)
        if (_cardInBay(bay) case final PipelineCard card)
          _open(card, BayRow.new),
      if (freeBays.isNotEmpty)
        FactoryGhost(
          onActivated: nextInLine == null ? null : _activationOf(nextInLine),
          child: Text(
            [
              if (openBays.isNotEmpty)
                [
                  openBays.length == 1
                      ? 'Bay ${openBays.single} free'
                      : '${openBays.length} bays free',
                  if (nextInLine != null)
                    'takes “${nextInLine.titles.first}” next',
                ].join(' · '),
              for (final bay in freeBays)
                if (_holdOn(bay) case final BayHold hold)
                  'Bay $bay ${hold.caption}',
            ].join('\n'),
            textAlign: TextAlign.center,
            style: FactoryText.note,
          ),
        ),
    ];
  }

  Widget _factoryHeading() {
    return Row(
      children: [
        Expanded(
          child: Text(
            isCompact
                ? 'Factory · no session'
                : 'Factory · lands and installs, no session',
            style: FactoryText.sectionTitle.copyWith(
              color: PipelineStage.deploying.color,
            ),
          ),
        ),
        if (isCompact) _deploysLink('Deploys ›'),
      ],
    );
  }

  Widget _deploysLink(String label) {
    return TextButton(
      style: TextButton.styleFrom(
        textStyle: FactoryText.control,
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onDeploysSelected,
      child: Text(label),
    );
  }

  List<PipelineCard> _mergingOn(MergeTrain train) => [
    ...pipeline
        .cardsAt(PipelineStage.merging)
        .where((card) => card.mergeTrain == train),
  ];

  String get _runningTrainHeading {
    final Duration? length = pipeline.runningTrainLength;
    final Duration? usual = pipeline.usualTrainLength;
    if (length == null) return MergeTrain.running.heading;
    return [
      '${MergeTrain.running.heading} · '
          '${FactoryPipeline.lengthCaption(length)}',
      if (usual != null) 'usual ${FactoryPipeline.lengthCaption(usual)}',
    ].join(', ');
  }

  /// The belt in the order a change travels it, left to right.
  Widget _belt() {
    final List<PipelineCard> running = _mergingOn(MergeTrain.running);
    final bool isTrainSlow = running.any((card) => card.isSlow);
    final Widget arrow = const Padding(
      padding: EdgeInsets.only(top: 40),
      child: Icon(Icons.arrow_forward, size: 16, color: EColors.textMuted),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ELayout.spaceSm,
      children: [
        _beltStop(
          pipeline.runningTrainLength == null
              ? MergeTrain.next.heading
              : '${MergeTrain.next.heading} · waits for this one',
          EColors.textMuted,
          _mergingOn(MergeTrain.next),
        ),
        arrow,
        _beltStop(
          _runningTrainHeading,
          isTrainSlow ? EColors.danger : PipelineStage.merging.color,
          running,
        ),
        arrow,
        _beltStop(
          PipelineStage.deploying.title,
          PipelineStage.deploying.color,
          [...pipeline.cardsAt(PipelineStage.deploying)],
          link: _deploysLink('Deploy queue ›'),
        ),
      ],
    );
  }

  Widget _beltStop(
    String heading,
    Color color,
    List<PipelineCard> cards, {
    Widget? link,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ELayout.spaceSm,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: ELayout.spaceSm,
            children: [
              Text(heading, style: FactoryText.control.copyWith(color: color)),
              ?link,
            ],
          ),
          for (final card in cards) _open(card, ChangeCard.new),
          if (cards.isEmpty)
            FactoryGhost(child: Text('nothing', style: FactoryText.note)),
        ],
      ),
    );
  }

  List<Widget> _beltRows() {
    final List<PipelineCard> running = _mergingOn(MergeTrain.running);
    return [
      for (final card in _mergingOn(MergeTrain.next)) _open(card, BeltRow.new),
      if (running.isNotEmpty)
        Text(
          _runningTrainHeading,
          style: FactoryText.note.copyWith(
            color: running.any((card) => card.isSlow)
                ? EColors.danger
                : PipelineStage.merging.color,
          ),
        ),
      for (final card in [
        ...running,
        ...pipeline.cardsAt(PipelineStage.deploying),
      ])
        _open(card, BeltRow.new),
    ];
  }
}
