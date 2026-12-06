import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

abstract final class _DenseFusedWellSizing() {
  static const oneLineCellHeight = 26.0;
  static const cellPadH = 8.0;
  static const iconSize = 14.0;
  static const statusEdgeWidth = 3.0;

  /// The leading slot fits the icon or a live cell's stop control.
  static const leadingWidth = 18.0;
  static const iconGap = 6.0;
}

/// One tappable cell inside an [WorkbenchActionCluster] well. It draws
/// exactly the text it is given; the column decides what to leave out.
class const WorkbenchActionClusterCell({
  required final IconData icon,

  /// Names the target beside the icon. Null when the icon alone names it.
  final String? title,

  /// Null disables the cell.
  required final VoidCallback? onActivated,

  /// Tints the icon, title, and live fill.
  required final Color accent,

  /// Everything the cell stands for (`Deploy to iPhone · 20h ago ·
  /// Changed`), including what it leaves out.
  required final String tooltip,

  /// Muted detail after or under the title (`3h ago`, `10.8k`).
  final String? detail,

  /// Styled text drawn in place of [detail].
  final TextSpan? styledDetail,

  /// Toned word trailing the line, or under a lone cell's title.
  final String? statusLabel,

  /// Tints the cell's fill and left edge, with or without [statusLabel].
  final EStatusTone? statusTone,

  /// Drawn in place of the icon while the action is live (a stop control).
  /// A cell with no text then draws its icon after it, so the target stays
  /// named.
  final Widget? liveControl,
  final bool live = false,

  /// Crosses out the title: the target does not exist for this project.
  final bool struckThrough = false,
});

/// Inset well of action cells, one per line, all at one shared [wellHeight]
/// so wells line up across a row and across rows.
class const WorkbenchActionCluster({
  super.key,
  required final List<WorkbenchActionClusterCell> cells,
}) extends StatelessWidget {
  /// Three one-line cells (the Debug Run column's Simulator, iPhone, Mac)
  /// and the two hairlines between them.
  static const wellHeight = _DenseFusedWellSizing.oneLineCellHeight * 3 + 2;

  /// Narrowest cell showing [textWidth] of text beside its icon.
  static double widthForText(double textWidth) =>
      _DenseFusedWellSizing.cellPadH * 2 +
      _DenseFusedWellSizing.leadingWidth +
      _DenseFusedWellSizing.iconGap +
      textWidth;

  /// Narrowest cell with no text: room for a live cell's stop control and
  /// the target icon after it.
  static double get iconOnlyWidth =>
      widthForText(_DenseFusedWellSizing.iconSize);

  @override
  Widget build(BuildContext context) {
    if (cells.isEmpty) return const SizedBox(height: wellHeight);
    const radius = ELayout.borderRadiusMd;
    return SizedBox(
      height: wellHeight,
      child: ESurface(
        kind: ESurfaceKind.inset,
        borderRadius: radius,
        child: ClipRRect(borderRadius: radius, child: _cellsStacked()),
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
          Expanded(
            // A lone cell has the whole well's height, so it puts its title
            // over its detail.
            child: _Cell(
              cell: cells[index],
              titleOverDetail: cells.length == 1 && cells[index].title != null,
            ),
          ),
        ],
      ],
    );
  }
}

class const _Cell({
  required final WorkbenchActionClusterCell cell,
  required final bool titleOverDetail,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Material(
      color: _statusColor == null
          ? Colors.transparent
          : _statusColor!.withValues(alpha: 0.07),
      child: Tooltip(
        message: cell.tooltip,
        child: InkWell(
          onTap: cell.onActivated,
          splashColor: cell.accent.withValues(alpha: 0.14),
          highlightColor: cell.accent.withValues(alpha: 0.06),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: _statusColor == null
                  ? null
                  : Border(
                      left: BorderSide(
                        color: _statusColor!.withValues(alpha: 0.5),
                        width: _DenseFusedWellSizing.statusEdgeWidth,
                      ),
                    ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _DenseFusedWellSizing.cellPadH,
              ),
              child: titleOverDetail ? _titleOverStatus() : _oneLine(),
            ),
          ),
        ),
      ),
    );
  }

  /// What the cell's fill and left edge take: its status, else the accent
  /// while live. Null leaves the cell plain.
  Color? get _statusColor =>
      cell.statusTone?.foreground ?? (cell.live ? cell.accent : null);

  Color get _titleColor => cell.onActivated == null
      ? cell.accent.withValues(alpha: 0.4)
      : cell.accent;

  TextStyle get _titleStyle => EText.label.small.copyWith(
    color: _titleColor,
    letterSpacing: 0.2,
    height: 1.15,
    decoration: cell.struckThrough ? TextDecoration.lineThrough : null,
    decorationColor: _titleColor,
  );

  TextStyle get _detailStyle =>
      EText.label.small.copyWith(color: EColors.textMuted, height: 1.15);

  TextStyle get _statusLineStyle =>
      _detailStyle.copyWith(fontWeight: FontWeight.w600);

  Icon get _targetIcon =>
      Icon(cell.icon, size: _DenseFusedWellSizing.iconSize, color: _titleColor);

  Widget get _leading => SizedBox(
    width: _DenseFusedWellSizing.leadingWidth,
    child: Center(child: cell.liveControl ?? _targetIcon),
  );

  bool get _hasDetail => cell.detail != null || cell.styledDetail != null;

  /// Icon, title, muted detail, then the status word at the line's end.
  Widget _oneLine() {
    final String? statusLabel = cell.statusLabel;
    final EStatusTone? statusTone = cell.statusTone;
    final bool hasText = cell.title != null || _hasDetail;
    return Row(
      children: [
        _leading,
        const SizedBox(width: _DenseFusedWellSizing.iconGap),
        if (hasText)
          Expanded(
            child: Text.rich(
              _titleAndDetailSpan,
              style: _detailStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          )
        else ...[
          if (cell.liveControl != null) _targetIcon,
          const Spacer(),
        ],
        if (statusLabel != null && statusTone != null) ...[
          ELayout.hSpace.xs,
          _StatusLabel(label: statusLabel, tone: statusTone),
        ],
      ],
    );
  }

  InlineSpan get _detailSpan =>
      cell.styledDetail ??
      TextSpan(text: cell.detail ?? '', style: _detailStyle);

  TextSpan get _titleAndDetailSpan {
    return TextSpan(
      children: [
        if (cell.title != null) ...[
          TextSpan(text: cell.title, style: _titleStyle),
          if (_hasDetail) TextSpan(text: '  ', style: _detailStyle),
        ],
        if (_hasDetail) _detailSpan,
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
                    color: Color.lerp(
                      statusTone.foreground,
                      EColors.textMuted,
                      0.45,
                    ),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              else if (_hasDetail)
                Text.rich(
                  _detailSpan,
                  style: _detailStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A one-line cell's status word: toned text after its detail. The cell's
/// tinted fill and left edge carry the status; the word only names it.
class const _StatusLabel({
  required final String label,
  required final EStatusTone tone,
}) extends StatelessWidget {
  static TextStyle get _labelStyle => EText.label.small.copyWith(
    fontSize: ELayout.typeSize(10),
    letterSpacing: 0.4,
    height: 1.0,
    fontWeight: FontWeight.w700,
  );

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: _labelStyle.copyWith(
        color: Color.lerp(tone.foreground, EColors.textMuted, 0.45),
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
