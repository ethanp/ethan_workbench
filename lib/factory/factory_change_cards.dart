import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../commit/file_diff_card.dart';
import '../projects/project_app_icon_tile.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';

/// The shapes a [PipelineCard] takes on the floor. Each opens something when
/// pressed: its leading item's page, and from another title that item's.
abstract class const _FloorCard({
  super.key,
  required final PipelineCard card,
  required final DateTime readAt,
  required final VoidCallback? onActivated,
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatelessWidget {
  String get appAndAge => [
    card.app,
    if (card.sentAt case final sentAt?)
      FactoryPipeline.lengthCaption(readAt.difference(sentAt)),
  ].join(' · ');

  Color get tone => card.needsUser ? needsUserColor : card.stage.color;

  Color? get warningTone => card.isSlow ? EColors.warning : null;

  /// The titles past the first, each opening its own item.
  Iterable<Widget> joinedTitles() => [
    for (final (index, title) in card.titles.indexed.skip(1))
      InkWell(
        onTap: index < card.feedbackIds.length
            ? () => onFeedbackSelected(card.feedbackIds[index])
            : null,
        child: Text(
          '+ $title',
          style: FactoryText.note.copyWith(color: EColors.textSecondary),
        ),
      ),
  ];

  Widget changedLines() => card.linesAdded == 0 && card.linesRemoved == 0
      ? const SizedBox.shrink()
      : ChangedLineCounts(
          added: card.linesAdded,
          removed: card.linesRemoved,
          style: FactoryText.note,
        );

  /// When it should be resolved, and the first time given once that slipped.
  Widget estimate() => Text.rich(
    TextSpan(
      children: [
        if (card.wasDueBy case final wasDueBy?)
          TextSpan(
            text: 'was ${FactoryPipeline.clock(wasDueBy)}  ',
            style: const TextStyle(color: EColors.warning),
          ),
        if (card.resolvedBy case final resolvedBy?)
          TextSpan(text: '~${FactoryPipeline.clock(resolvedBy)}'),
      ],
    ),
    style: FactoryText.note,
  );

  Widget linesAndEstimate() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [changedLines(), estimate()],
  );

  Widget? claudeAction(TextStyle style) {
    final ClaudeAction? action = card.claudeAction;
    return action == null
        ? null
        : ClaudeActionLine(action: action, style: style);
  }

  Widget surface({
    required Widget child,
    Color? border,
    EdgeInsets padding = const EdgeInsets.all(10),
  }) {
    final BorderRadius radius = ELayout.borderRadius(ELayout.radiusXl);
    return Container(
      foregroundDecoration: border == null
          ? null
          : BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: border),
            ),
      child: ESurface(
        kind: ESurfaceKind.row,
        borderRadius: radius,
        padding: padding,
        onActivated: onActivated,
        child: child,
      ),
    );
  }
}

/// A session bay with its change large: what Claude is doing and how far its
/// plan is.
class const BayTile({
  super.key,
  required super.card,
  required super.readAt,
  required super.onActivated,
  required super.onFeedbackSelected,
}) extends _FloorCard {
  static const minHeight = 250.0;

  @override
  Widget build(BuildContext context) {
    return surface(
      border: tone.withValues(alpha: 0.7),
      padding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: minHeight - 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: ELayout.spaceMd,
          children: [_change(), _sessionAtWork()],
        ),
      ),
    );
  }

  Widget _change() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Bay ${card.bay}', style: FactoryText.sectionTitle),
            Text(
              card.stage.title,
              style: FactoryText.control.copyWith(color: tone),
            ),
          ],
        ),
        Row(
          spacing: 6,
          children: [
            ProjectAppIconTile(iconPngBytes: card.iconPngBytes, size: 20),
            Expanded(child: Text(appAndAge, style: FactoryText.note)),
          ],
        ),
        Text(
          card.titles.first,
          style: FactoryText.tileTitle,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
        ),
        ...joinedTitles(),
      ],
    );
  }

  Widget _sessionAtWork() {
    final int doneCount = card.plan.where((step) => step.doneAt != null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        if (card.detail.isNotEmpty)
          Text(
            card.detail,
            style: FactoryText.note.copyWith(
              color: card.isSlow ? EColors.danger : tone,
            ),
          ),
        ?claudeAction(FactoryText.summary.copyWith(color: EColors.textPrimary)),
        if (card.plan.isNotEmpty) ...[
          Text(
            [
              if (doneCount < card.plan.length) ...[
                'Step ${doneCount + 1} of ${card.plan.length}',
                card.plan.firstWhere((step) => step.doneAt == null).title,
              ] else
                'All ${card.plan.length} steps done',
            ].join(' · '),
            style: FactoryText.note,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Row(
            spacing: 4,
            children: [
              for (final step in card.plan)
                Expanded(
                  child: Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: step.doneAt != null
                          ? tone
                          : EColors.borderStrong.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
            ],
          ),
        ],
        linesAndEstimate(),
      ],
    );
  }
}

/// A [BayTile] on a narrow screen.
class const BayRow({
  super.key,
  required super.card,
  required super.readAt,
  required super.onActivated,
  required super.onFeedbackSelected,
}) extends _FloorCard {
  @override
  Widget build(BuildContext context) {
    final int doneCount = card.plan.where((step) => step.doneAt != null).length;
    return surface(
      border: tone.withValues(alpha: 0.7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Row(
            spacing: 6,
            children: [
              ProjectAppIconTile(iconPngBytes: card.iconPngBytes, size: 20),
              Expanded(
                child: Text(
                  'Bay ${card.bay} · ${card.app}',
                  style: FactoryText.note,
                ),
              ),
              Text(
                card.stage.title,
                style: FactoryText.control.copyWith(color: tone),
              ),
            ],
          ),
          Text(card.titles.first, style: FactoryText.cardTitle),
          ...joinedTitles(),
          if (card.detail.isNotEmpty)
            Text(
              card.detail,
              style: FactoryText.note.copyWith(
                color: card.isSlow ? EColors.danger : tone,
              ),
            ),
          ?claudeAction(
            FactoryText.note.copyWith(color: EColors.textSecondary),
          ),
          if (card.plan.isNotEmpty)
            LinearProgressIndicator(
              value: doneCount / card.plan.length,
              minHeight: 3,
              color: tone,
              backgroundColor: EColors.borderStrong.withValues(alpha: 0.4),
            ),
        ],
      ),
    );
  }
}

/// A change with no bay, as the belt and the free bay hold it.
class const ChangeCard({
  super.key,
  required super.card,
  required super.readAt,
  required super.onActivated,
  required super.onFeedbackSelected,
}) extends _FloorCard {
  @override
  Widget build(BuildContext context) {
    return surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 5,
        children: [
          Row(
            spacing: 6,
            children: [
              ProjectAppIconTile(iconPngBytes: card.iconPngBytes, size: 18),
              Expanded(child: Text(appAndAge, style: FactoryText.note)),
            ],
          ),
          Text(card.titles.first, style: FactoryText.cardTitle),
          ...joinedTitles(),
          if (card.detail.isNotEmpty)
            Text(
              card.detail,
              style: FactoryText.note.copyWith(
                color: warningTone ?? card.stage.color,
              ),
            ),
          if (card.elapsedShare case final elapsedShare?)
            LinearProgressIndicator(
              value: elapsedShare,
              minHeight: 3,
              color: warningTone ?? tone,
              backgroundColor: EColors.borderStrong.withValues(alpha: 0.4),
            ),
          linesAndEstimate(),
        ],
      ),
    );
  }
}

/// A change in one line of title and one of state.
class const BeltRow({
  super.key,
  required super.card,
  required super.readAt,
  required super.onActivated,
  required super.onFeedbackSelected,
}) extends _FloorCard {
  /// What the row says at its end. A merging change has no
  /// [PipelineCard.brief]: the floor heads the running train's rows, so those
  /// say when they should be resolved.
  String get _state => switch (card.mergeTrain) {
    null => card.brief,
    MergeTrain.next => MergeTrain.next.heading.toLowerCase(),
    MergeTrain.running => '~${FactoryPipeline.clock(card.resolvedBy!)}',
  };

  @override
  Widget build(BuildContext context) {
    return surface(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: ELayout.spaceSm,
            children: [
              ProjectAppIconTile(iconPngBytes: card.iconPngBytes, size: 18),
              Expanded(
                child: Text(
                  card.titles.first,
                  style: FactoryText.cardTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                _state,
                textAlign: TextAlign.end,
                style: FactoryText.note.copyWith(color: warningTone ?? tone),
              ),
            ],
          ),
          ...joinedTitles(),
          ?claudeAction(FactoryText.note),
        ],
      ),
    );
  }
}

/// The one change that waits for the user, across the top of the floor.
class const NeedsYouBanner({
  super.key,
  required super.card,
  required super.readAt,
  required super.onActivated,
  required super.onFeedbackSelected,
}) extends _FloorCard {
  @override
  Widget build(BuildContext context) {
    return surface(
      border: needsUserColor,
      child: Row(
        spacing: ELayout.spaceSm,
        children: [
          ProjectAppIconTile(iconPngBytes: card.iconPngBytes, size: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Waits for you · ${card.titles.first}',
                  style: FactoryText.cardTitle,
                ),
                ...joinedTitles(),
                Text(
                  card.detail,
                  style: FactoryText.note.copyWith(color: needsUserColor),
                ),
              ],
            ),
          ),
          if (onActivated != null)
            const Icon(Icons.chevron_right, color: needsUserColor),
        ],
      ),
    );
  }
}

/// An outline where nothing stands.
class const FactoryGhost({
  super.key,
  required final Widget child,
  final double minHeight = 0,
  final VoidCallback? onActivated,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final BorderRadius radius = ELayout.borderRadius(ELayout.radiusXl);
    return InkWell(
      onTap: onActivated,
      borderRadius: radius,
      child: Container(
        constraints: BoxConstraints(minHeight: minHeight),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: EColors.borderStrong),
        ),
        child: child,
      ),
    );
  }
}

/// The step, cut short when it is long, with its duration always in view. Both
/// turn to the warning color once the session may be stuck on it.
class const ClaudeActionLine({
  super.key,
  required final ClaudeAction action,
  required final TextStyle style,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TextStyle actionStyle = action.isLikelyStuck
        ? style.copyWith(color: EColors.warning)
        : style;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      spacing: ELayout.spaceSm,
      children: [
        Expanded(
          child: Text(
            action.step,
            style: actionStyle,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(action.duration, style: actionStyle),
      ],
    );
  }
}
