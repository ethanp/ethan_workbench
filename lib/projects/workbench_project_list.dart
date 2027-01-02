import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'workbench_row_layout.dart';

/// The project list as one table: its status line, then a panel holding the
/// column headers (pinned while the rows scroll under them) and a row per
/// entry, hairlines between entries.
class const WorkbenchProjectList({
  required final Widget columnHeaders,

  /// Above the panel: when what it shows was last checked. Null where that is
  /// said for the whole app.
  required final Widget? statusLine,
  required final int entryCount,

  /// A project, repo group or database row per entry.
  required final Widget Function(int index) entryBuilder,
  required final Future<void> Function() onRefresh,
}) extends StatelessWidget {
  static const _panelColor = EColors.backgroundLift;

  /// The column headers' band: a shade under the panel, opaque so rows
  /// scrolling beneath it stay hidden.
  static final Color _headerBandColor = Color.alphaBlend(
    Colors.black.withValues(alpha: 0.2),
    _panelColor,
  );

  static Color get _hairlineColor => EColors.border.withValues(alpha: 0.7);

  @override
  Widget build(BuildContext context) {
    final bool compact = EWidthClass.of(context).isCompact;
    final double listPadH = WorkbenchRowLayout.listPadH(compact: compact);
    return EPullToRefresh(
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              listPadH,
              ELayout.spaceSm,
              listPadH,
              statusLine == null ? 0 : ELayout.spaceSm,
            ),
            sliver: SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal:
                      WorkbenchRowLayout.panelBorderWidth +
                      WorkbenchRowLayout.rowPadH,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: statusLine,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              listPadH,
              0,
              listPadH,
              ELayout.spaceXl,
            ),
            sliver: _panel(),
          ),
        ],
      ),
    );
  }

  Widget _panel() {
    final BorderRadius panelRadius = BorderRadius.circular(
      WorkbenchRowLayout.panelRadius,
    );
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: _panelColor,
        borderRadius: panelRadius,
        border: Border.all(
          color: EColors.border,
          width: WorkbenchRowLayout.panelBorderWidth,
        ),
      ),
      sliver: SliverPadding(
        padding: const EdgeInsets.all(WorkbenchRowLayout.panelBorderWidth),
        sliver: SliverMainAxisGroup(
          slivers: [
            PinnedHeaderSliver(child: _headerBand(panelRadius)),
            SliverList.separated(
              itemCount: entryCount,
              itemBuilder: (context, index) => entryBuilder(index),
              separatorBuilder: (context, index) =>
                  Divider(height: 1, thickness: 1, color: _hairlineColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerBand(BorderRadius panelRadius) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _headerBandColor,
        borderRadius: BorderRadius.vertical(
          top:
              panelRadius.topLeft -
              const Radius.circular(WorkbenchRowLayout.panelBorderWidth),
        ),
        border: Border(bottom: BorderSide(color: _hairlineColor)),
      ),
      child: columnHeaders,
    );
  }
}
