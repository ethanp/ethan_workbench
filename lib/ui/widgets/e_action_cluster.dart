import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

abstract final class _DenseFusedWellSizing() {
  static const oneLineCellHeight = 30.0;
  static const cellPadH = 8.0;
  static const condensedPadH = 4.0;
  static const condensedMaxWidth = 84.0;
  static const iconSize = 14.0;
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
  required final String title,

  /// Null disables the cell.
  required final VoidCallback? onActivated,

  /// Tints the icon, title, and live fill.
  required final Color accent,

  /// Muted detail after or under the title (`3h ago`, `Debug`).
  final String? detail,

  /// Styled text drawn in place of [detail]; [detail] still feeds the
  /// tooltip.
  final TextSpan? styledDetail,

  /// Icon + this label when the cell is too narrow for its title.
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
            ? cell.title
            : '${cell.title} · $tooltipDetail',
        child: InkWell(
          onTap: cell.onActivated,
          splashColor: cell.accent.withValues(alpha: 0.14),
          highlightColor: cell.accent.withValues(alpha: 0.06),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth <=
                  _DenseFusedWellSizing.condensedMaxWidth) {
                return _iconAndCondensedLabel();
              }
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _DenseFusedWellSizing.cellPadH,
                ),
                child:
                    constraints.maxHeight <
                        _DenseFusedWellSizing.twoLineMinHeight
                    ? _titleBesideDetail()
                    : _titleOverStatus(),
              );
            },
          ),
        ),
      ),
    );
  }

  Color get _titleColor => cell.onActivated == null
      ? cell.accent.withValues(alpha: 0.4)
      : cell.accent;

  TextStyle get _titleStyle => EText.label.small.copyWith(
    color: _titleColor,
    letterSpacing: 0.2,
    height: 1.15,
  );

  TextStyle get _detailStyle => EText.caption.copyWith(
    color: EColors.textMuted,
    fontSize: ELayout.typeSize(12),
    height: 1.15,
  );

  Widget get _leading =>
      cell.liveControl ??
      Icon(cell.icon, size: _DenseFusedWellSizing.iconSize, color: _titleColor);

  /// One line: icon, title, muted detail, then the status chip.
  Widget _titleBesideDetail() {
    final String? statusLabel = cell.statusLabel;
    final EStatusTone? statusTone = cell.statusTone;
    return Row(
      children: [
        _leading,
        const SizedBox(width: _DenseFusedWellSizing.iconGap),
        Text(cell.title, style: _titleStyle, maxLines: 1),
        const SizedBox(width: _DenseFusedWellSizing.iconGap),
        Expanded(child: _detailText()),
        if (statusLabel != null && statusTone != null) ...[
          const SizedBox(width: ELayout.spaceXs),
          _StatusInCell(label: statusLabel, tone: statusTone),
        ],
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
                cell.title,
                style: _titleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (statusLabel != null && statusTone != null)
                Text(
                  statusLabel,
                  style: _detailStyle.copyWith(
                    color: statusTone.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              else
                _detailText(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _detailText() {
    if (cell.styledDetail != null) {
      return Text.rich(
        cell.styledDetail!,
        style: _detailStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return Text(
      cell.detail ?? '',
      style: _detailStyle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _iconAndCondensedLabel() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: _DenseFusedWellSizing.condensedPadH,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _leading,
          if (cell.condensedLabel != null) ...[
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                cell.condensedLabel!,
                style: _titleStyle.copyWith(
                  fontSize: ELayout.typeSize(11),
                  color: cell.statusTone?.foreground ?? _titleColor,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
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
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tone.background.withValues(alpha: 0.95),
        borderRadius: ELayout.borderRadiusPill,
        border: Border.all(color: tone.foreground.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          label,
          style: EText.label.small.copyWith(
            color: tone.foreground,
            fontSize: ELayout.typeSize(9.5),
            letterSpacing: 0.4,
            height: 1.0,
            fontWeight: FontWeight.w700,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
