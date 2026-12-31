import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'factory_pipeline.dart';

extension PipelineStageColor on PipelineStage {
  Color get color => switch (this) {
    PipelineStage.waiting => EColors.textMuted,
    PipelineStage.working => EColors.accentGlow,
    PipelineStage.testing => const Color(0xFF4DC4DD),
    PipelineStage.merging => EColors.warning,
    PipelineStage.deploying => EColors.success,
  };
}

/// A change nothing moves until the user does something.
const needsUserColor = Color(0xFFE88BB8);

/// The Factory tab's type, at the sizes of its approved design and denser than
/// the shared scale: Fraunces for the headline and section titles, Source Sans
/// for names, figures and details.
abstract final class FactoryText() {
  static TextStyle get headline => EText.serifTitle(24);
  static TextStyle get sectionTitle => EText.serifTitle(15);
  static TextStyle get installedBy => _emphasized(19);
  static TextStyle get appName => _emphasized(13);
  static TextStyle get control => _emphasized(13);
  static TextStyle get changeTitle => _emphasized(12.5);
  static TextStyle get summary => _detail(13);
  static TextStyle get installedChip => _detail(12);
  static TextStyle get note => _detail(11.5);

  static TextStyle get lineHeadline => EText.serifTitle(23.5);
  static TextStyle get lineStage => EText.serifTitle(17.5);
  static TextStyle get lineSummary => _detail(13);
  static TextStyle get lineTitle =>
      EText.body.small.copyWith(fontSize: 13.5, color: EColors.textPrimary);
  static TextStyle get lineBrief => _detail(12.5);

  static TextStyle _emphasized(double size) => EText.body.small.copyWith(
    fontSize: size,
    fontWeight: EText.emphasisWeight,
    color: EColors.textPrimary,
    height: 1.25,
  );

  static TextStyle _detail(double size) =>
      EText.body.small.muted.copyWith(fontSize: size, height: 1.25);
}

/// The pipeline by app and stage, a column per stage.
class const FactoryLanes({super.key, required final FactoryPipeline pipeline})
    extends StatelessWidget {
  static const _appColumn = 112.0;
  static const _installedByColumn = 92.0;

  @override
  Widget build(BuildContext context) {
    return Table(
      columnWidths: {
        0: const FixedColumnWidth(_appColumn),
        for (final stage in PipelineStage.values)
          stage.index + 1: const FlexColumnWidth(),
        PipelineStage.values.length + 1: const FixedColumnWidth(
          _installedByColumn,
        ),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
      border: TableBorder(
        horizontalInside: BorderSide(color: EColors.border),
        bottom: BorderSide(color: EColors.border),
      ),
      children: [
        TableRow(
          children: [
            const SizedBox.shrink(),
            for (final stage in PipelineStage.values) _stageHeading(stage),
            Align(
              alignment: Alignment.centerRight,
              child: Text('Installed by', style: FactoryText.note),
            ),
          ],
        ),
        for (final lane in pipeline.lanes)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: ELayout.spaceSm),
                child: _AppName(app: lane.app, iconPngBytes: lane.iconPngBytes),
              ),
              for (final stage in PipelineStage.values) _stageCell(lane, stage),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: ELayout.spaceSm),
                child: _InstalledBy(lane: lane),
              ),
            ],
          ),
      ],
    );
  }

  Color? _chokepointTint(PipelineStage stage, {required double alpha}) =>
      stage == pipeline.chokepoint
      ? stage.color.withValues(alpha: alpha)
      : null;

  Widget _stageHeading(PipelineStage stage) {
    final bool isChokepoint = stage == pipeline.chokepoint;
    return Container(
      decoration: BoxDecoration(
        color: _chokepointTint(stage, alpha: 0.18),
        border: isChokepoint
            ? Border(bottom: BorderSide(color: stage.color, width: 3))
            : null,
      ),
      padding: const EdgeInsets.all(6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(stage.title, style: FactoryText.sectionTitle),
          Text(
            pipeline.stageCaptions[stage]!,
            style: isChokepoint
                ? FactoryText.note.copyWith(color: stage.color)
                : FactoryText.note,
          ),
        ],
      ),
    );
  }

  Widget _stageCell(PipelineLane lane, PipelineStage stage) {
    return Container(
      color: _chokepointTint(stage, alpha: 0.07),
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ELayout.spaceXs,
        children: [
          for (final card in lane.cards)
            if (card.stage == stage) _ChangeCard(card: card),
        ],
      ),
    );
  }
}

class const _AppName({
  required final String app,
  required final Uint8List? iconPngBytes,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        ProjectAppIconTile(iconPngBytes: iconPngBytes, size: 20),
        Expanded(
          child: FutureBuilder<Color>(
            future: iconPngBytes == null
                ? null
                : ProjectAppIconTile.titleColor(iconPngBytes!),
            builder: (context, sampled) => Text(
              app,
              style: FactoryText.appName.copyWith(color: sampled.data),
            ),
          ),
        ),
      ],
    );
  }
}

class const _InstalledBy({required final PipelineLane lane})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final DateTime? installedBy = lane.installedBy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          installedBy == null
              ? '–'
              : '${lane.isRough ? '~' : ''}'
                    '${FactoryPipeline.clock(installedBy)}',
          style: FactoryText.installedBy.copyWith(
            color: lane.isLate ? EColors.warning : null,
          ),
        ),
        Text(
          lane.installedByNote,
          style: FactoryText.note,
          textAlign: TextAlign.end,
        ),
      ],
    );
  }
}

class const _ChangeCard({required final PipelineCard card})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final Color tone = card.needsUser ? needsUserColor : card.stage.color;
    return Container(
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border(left: BorderSide(color: tone, width: 3)),
      ),
      padding: const EdgeInsets.fromLTRB(8, 5, 6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            card.titles.join('\n'),
            style: FactoryText.changeTitle,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          if (card.detail.isNotEmpty)
            Text(
              card.detail,
              style: FactoryText.note.copyWith(
                color: card.isSlow ? EColors.danger : null,
              ),
            ),
          if (card.claudeAction case final claudeAction?)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: ClaudeActionLine(
                action: claudeAction,
                style: FactoryText.note.copyWith(color: EColors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// The step, cut short when it is long, with its duration always in view.
class const ClaudeActionLine({
  super.key,
  required final ClaudeAction action,
  required final TextStyle style,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      spacing: ELayout.spaceSm,
      children: [
        Expanded(
          child: Text(
            action.step,
            style: style,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(action.duration, style: style),
      ],
    );
  }
}
