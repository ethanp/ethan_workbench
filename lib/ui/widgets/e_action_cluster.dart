import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

abstract final class _DenseFusedWellSizing() {
  static const oneLineCellHeight = 30.0;
  static const cellPadH = 8.0;
  static const condensedPadH = 4.0;
  static const iconSize = 14.0;

  /// The leading slot fits the icon or a live cell's stop control.
  static const leadingWidth = 18.0;
  static const iconGap = 6.0;

  /// A cell shorter than this puts its detail beside its title.
  static const twoLineMinHeight = 40.0;
}

/// How an [EActionCluster] lays out its cells inside the well.
enum EActionClusterArrangement() {
  /// One cell per line, each at the well's full width.
  stacked,

  /// Tiles in a row, each at the well's full height.
  sideBySide,
}

/// One tappable cell inside an [EActionCluster] well.
class const EActionClusterCell({
  required final IconData icon,

  /// Names the target beside the icon. Null when the icon alone names it;
  /// [actionName] then names it in the tooltip.
  final String? title,

  /// Null disables the cell.
  required final VoidCallback? onActivated,

  /// Tints the icon, title, and live fill.
  required final Color accent,

  /// The tooltip's name for the action when [title] names only its target
  /// (`Run on Simulator` for a `Simulator` tile).
  final String? actionName,

  /// Muted detail after or under the title (`3h ago`, `Debug`).
  final String? detail,

  /// Styled text drawn in place of [detail]; [detail] still feeds the
  /// tooltip.
  final TextSpan? styledDetail,

  /// Icon + this label when the title would not fit.
  final String? condensedLabel,

  /// Status inside the cell: a chip on a one-line cell, the toned second
  /// line of a two-line tile.
  final String? statusLabel,
  final EStatusTone? statusTone,

  /// Drawn in place of the icon while the action is live (a stop control).
  final Widget? liveControl,
  final bool live = false,
});

/// Inset well of action cells, all at one shared [wellHeight] so wells
/// line up across a row and across rows.
class const EActionCluster({
  super.key,
  required final EActionClusterArrangement arrangement,
  required final List<EActionClusterCell> cells,
}) extends StatelessWidget {
  /// Two one-line cells and the hairline between them.
  static const wellHeight = _DenseFusedWellSizing.oneLineCellHeight * 2 + 1;

  @override
  Widget build(BuildContext context) {
    if (cells.isEmpty) return const SizedBox(height: wellHeight);
    const radius = ELayout.borderRadiusMd;
    return SizedBox(
      height: wellHeight,
      child: ESurface(
        kind: ESurfaceKind.inset,
        borderRadius: radius,
        child: ClipRRect(
          borderRadius: radius,
          child: switch (arrangement) {
            EActionClusterArrangement.stacked => _cellsStacked(),
            EActionClusterArrangement.sideBySide => _cellsSideBySide(),
          },
        ),
      ),
    );
  }

  Widget _cellsStacked() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < cells.length; index++) ...[
          if (index > 0)
            Divider(
              height: 1,
              thickness: 1,
              color: EColors.border.withValues(alpha: 0.85),
            ),
          Expanded(child: _Cell(cell: cells[index])),
        ],
      ],
    );
  }

  Widget _cellsSideBySide() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < cells.length; index++) ...[
          if (index > 0)
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: EColors.border.withValues(alpha: 0.85),
            ),
          Expanded(child: _Cell(cell: cells[index])),
        ],
      ],
    );
  }
}

class const _Cell({required final EActionClusterCell cell})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final String? tooltipDetail = cell.statusLabel ?? cell.detail;
    return Material(
      color: cell.live
          ? cell.accent.withValues(alpha: 0.1)
          : Colors.transparent,
      child: Tooltip(
        message: tooltipDetail == null || tooltipDetail.isEmpty
            ? cell.actionName ?? cell.title ?? ''
            : '${cell.actionName ?? cell.title ?? ''} · $tooltipDetail',
        child: InkWell(
          onTap: cell.onActivated,
          splashColor: cell.accent.withValues(alpha: 0.14),
          highlightColor: cell.accent.withValues(alpha: 0.06),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bool twoLines =
                  constraints.maxHeight >=
                  _DenseFusedWellSizing.twoLineMinHeight;
              if (constraints.maxWidth <
                  _widthForFullText(context, twoLines: twoLines)) {
                return _iconAndCondensedLabel(context, cellWidth: constraints.maxWidth);
              }
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _DenseFusedWellSizing.cellPadH,
                ),
                child: !twoLines
                    ? _titleBesideDetail(
                        context,
                        lineWidth:
                            constraints.maxWidth -
                            _DenseFusedWellSizing.cellPadH * 2,
                      )
                    : _titleOverStatus(),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Below this the title (or, on a two-line tile, the status or detail
  /// under it) would truncate, so the cell shows its icon and condensed
  /// label instead.
  double _widthForFullText(BuildContext context, {required bool twoLines}) {
    final double titleWidth = (cell.title ?? '').laidOutWidthIn(
      context,
      _titleStyle,
    );
    final double secondLineWidth = !twoLines
        ? 0
        : cell.statusLabel != null
        ? cell.statusLabel!.laidOutWidthIn(context, _statusLineStyle)
        : _detailSpan.laidOutWidthIn(context, style: _detailStyle);
    return _DenseFusedWellSizing.cellPadH * 2 +
        _DenseFusedWellSizing.leadingWidth +
        _DenseFusedWellSizing.iconGap +
        (titleWidth > secondLineWidth ? titleWidth : secondLineWidth);
  }

  Color get _titleColor => cell.onActivated == null
      ? cell.accent.withValues(alpha: 0.4)
      : cell.accent;

  TextStyle get _titleStyle => EText.label.small.copyWith(
    color: _titleColor,
    letterSpacing: 0.2,
    height: 1.15,
  );

  TextStyle get _detailStyle => EText.label.small.copyWith(
    color: EColors.textMuted,
    height: 1.15,
  );

  TextStyle get _statusLineStyle =>
      _detailStyle.copyWith(fontWeight: FontWeight.w600);

  Widget get _leading => SizedBox(
    width: _DenseFusedWellSizing.leadingWidth,
    child: Center(
      child:
          cell.liveControl ??
          Icon(
            cell.icon,
            size: _DenseFusedWellSizing.iconSize,
            color: _titleColor,
          ),
    ),
  );

  /// One line: icon, title, muted detail, then the status chip. Short of
  /// room, the title goes first (the icon and tooltip still name the
  /// target), then the detail, so the status chip always reads whole.
  Widget _titleBesideDetail(BuildContext context, {required double lineWidth}) {
    final String? statusLabel = cell.statusLabel;
    final EStatusTone? statusTone = cell.statusTone;
    final _StatusInCell? status = statusLabel == null || statusTone == null
        ? null
        : _StatusInCell(label: statusLabel, tone: statusTone);
    final double textWidth =
        lineWidth -
        _DenseFusedWellSizing.leadingWidth -
        _DenseFusedWellSizing.iconGap -
        (statusLabel == null || status == null
            ? 0
            : ELayout.spaceXs +
                  _StatusInCell.laidOutWidthIn(context, statusLabel));
    final bool titleFits =
        cell.title != null &&
        _titleAndDetailSpan(showTitle: true)
                .laidOutWidthIn(context, style: _detailStyle) <=
            textWidth;
    final bool detailFits =
        _detailSpan.laidOutWidthIn(context, style: _detailStyle) <= textWidth;
    final bool showsText = titleFits || detailFits;
    return Row(
      children: [
        _leading,
        const SizedBox(width: _DenseFusedWellSizing.iconGap),
        if (showsText) ...[
          Expanded(
            child: Text.rich(
              _titleAndDetailSpan(showTitle: titleFits || !detailFits),
              style: _detailStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (status != null) ...[
            ELayout.hSpace.xs,
            status,
          ],
        ] else
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: status),
          ),
      ],
    );
  }

  InlineSpan get _detailSpan =>
      cell.styledDetail ??
      TextSpan(text: cell.detail ?? '', style: _detailStyle);

  TextSpan _titleAndDetailSpan({required bool showTitle}) {
    return TextSpan(
      children: [
        if (showTitle && cell.title != null) ...[
          TextSpan(text: cell.title, style: _titleStyle),
          TextSpan(text: '  ', style: _detailStyle),
        ],
        _detailSpan,
      ],
    );
  }

  /// Two lines: icon + title, then the toned status (or muted detail).
  Widget _titleOverStatus() {
    final String? statusLabel = cell.statusLabel;
    final EStatusTone? statusTone = cell.statusTone;
    return Row(
      children: [
        _leading,
        const SizedBox(width: _DenseFusedWellSizing.iconGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                cell.title ?? '',
                style: _titleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (statusLabel != null && statusTone != null)
                Text(
                  statusLabel,
                  style: _statusLineStyle.copyWith(
                    color: statusTone.foreground,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              else if (cell.detail != null || cell.styledDetail != null)
                _detailText(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _detailText() {
    return Text.rich(
      _detailSpan,
      style: _detailStyle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// The icon alone when even the condensed label would not fit; the
  /// tooltip still names the target. A live cell's stop control replaces its
  /// icon, so without the label it keeps the target icon beside the stop.
  Widget _iconAndCondensedLabel(
    BuildContext context, {
    required double cellWidth,
  }) {
    final String? condensedLabel = cell.condensedLabel;
    final TextStyle condensedStyle = _titleStyle.copyWith(
      fontSize: ELayout.typeSize(11),
      color: cell.statusTone?.foreground ?? _titleColor,
    );
    const double labelGap = 3;
    final bool labelFits =
        condensedLabel != null &&
        condensedLabel.laidOutWidthIn(context, condensedStyle) <=
            cellWidth -
                _DenseFusedWellSizing.condensedPadH * 2 -
                _DenseFusedWellSizing.leadingWidth -
                labelGap;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: _DenseFusedWellSizing.condensedPadH,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (cell.liveControl != null && !labelFits)
            Icon(
              cell.icon,
              size: _DenseFusedWellSizing.iconSize,
              color: _titleColor,
            ),
          _leading,
          if (labelFits) ...[
            const SizedBox(width: labelGap),
            Text(condensedLabel, style: condensedStyle, maxLines: 1),
          ],
        ],
      ),
    );
  }
}

/// Small status chip that sits inside a one-line cell, after its detail.
class const _StatusInCell({
  required final String label,
  required final EStatusTone tone,
}) extends StatelessWidget {
  static const _labelPadH = 6.0;
  static const _borderWidth = 1.0;

  static TextStyle get _labelStyle => EText.label.small.copyWith(
    fontSize: ELayout.typeSize(9.5),
    letterSpacing: 0.4,
    height: 1.0,
    fontWeight: FontWeight.w700,
  );

  /// The chip's full width, so a cell can give it room before its text.
  static double laidOutWidthIn(BuildContext context, String label) =>
      label.laidOutWidthIn(context, _labelStyle) +
      (_labelPadH + _borderWidth) * 2;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tone.background.withValues(alpha: 0.95),
        borderRadius: ELayout.borderRadiusPill,
        border: Border.all(
          color: tone.foreground.withValues(alpha: 0.4),
          width: _borderWidth,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: _labelPadH,
          vertical: 2,
        ),
        child: Text(
          label,
          style: _labelStyle.copyWith(color: tone.foreground),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
