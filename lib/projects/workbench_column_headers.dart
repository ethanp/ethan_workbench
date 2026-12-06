import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'workbench_row_layout.dart';

/// DEBUG RUN / DEPLOY / SOURCE, once above the project list, each over its
/// well. A column's action for every project (Deploy changed, Line age) sits
/// beside its label.
class const WorkbenchColumnHeaders({
  required final WorkbenchRowColumns columns,
  final WorkbenchColumnHeaderAction? deployAction,

  /// When the Changed chips were last checked, on a line under DEPLOY.
  final Widget? deployChangesCheckedCaption,
  final WorkbenchColumnHeaderAction? sourceAction,
}) extends StatelessWidget {
  /// Every label sits on a line as tall as a header action, so labels with
  /// and without one line up.
  static const _labelLineHeight = 22.0;

  @override
  Widget build(BuildContext context) {
    final compact = EWidthClass.of(context).isCompact;
    final double columnGap = compact
        ? WorkbenchRowLayout.compactColumnGap
        : WorkbenchRowLayout.columnGap;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact
            ? WorkbenchRowLayout.compactRowPadH
            : WorkbenchRowLayout.rowPadH,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final WorkbenchRowSlotWidths widths = columns.widthsFor(
            constraints.maxWidth,
            compact: compact,
            textScale: MediaQuery.textScalerOf(context).scale(1),
          );
          final headers = <Widget>[];
          void addHeader(
            double width,
            String label, {
            String? shortLabel,
            WorkbenchColumnHeaderAction? action,
            Widget? caption,
          }) {
            if (width <= 0) return;
            if (headers.isNotEmpty) headers.add(SizedBox(width: columnGap));
            final String shownLabel =
                shortLabel != null &&
                    width <
                        _ColumnLabel.indent +
                            label.laidOutWidthIn(
                              context,
                              _ColumnLabel.textStyle,
                            )
                ? shortLabel
                : label;
            final bool actionFits =
                action != null &&
                width >=
                    _ColumnLabel.indent +
                        shownLabel.laidOutWidthIn(
                          context,
                          _ColumnLabel.textStyle,
                        ) +
                        ELayout.spaceSm +
                        _ColumnHeaderActionButton.iconOnlyWidth;
            final Widget labelAndAction = SizedBox(
              height: _labelLineHeight,
              child: Row(
                children: [
                  if (actionFits) ...[
                    _ColumnLabel(shownLabel),
                    ELayout.hSpace.sm,
                    Flexible(child: _ColumnHeaderActionButton(action: action)),
                  ] else
                    Flexible(child: _ColumnLabel(shownLabel)),
                ],
              ),
            );
            headers.add(
              SizedBox(
                width: width,
                child: caption == null
                    ? labelAndAction
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          labelAndAction,
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: caption,
                          ),
                        ],
                      ),
              ),
            );
          }

          addHeader(widths.run, 'DEBUG RUN', shortLabel: 'RUN');
          addHeader(
            widths.deploy,
            'DEPLOY',
            action: deployAction,
            caption: deployChangesCheckedCaption,
          );
          addHeader(widths.source, 'SOURCE', action: sourceAction);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widths.identity > 0)
                SizedBox(width: widths.identity + ELayout.spaceMd),
              ...headers,
            ],
          );
        },
      ),
    );
  }
}

class const _ColumnLabel(final String label) extends StatelessWidget {
  static const indent = 8.0;

  static TextStyle get textStyle => EText.body.tiny.copyWith(
    color: EColors.textMuted,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
    height: 1.0,
  );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: indent),
      // An icons-only column can be narrower than its label; the label runs
      // on into the gap rather than truncating to `DE…`.
      child: Text(
        label,
        style: textStyle,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
      ),
    );
  }
}

/// A column header's action across every project.
class const WorkbenchColumnHeaderAction({
  required final IconData icon,
  required final String title,

  /// Muted count or size after the title (`12`, `187.5k`).
  required final String detail,
  required final Color accent,

  /// Null disables the action.
  required final VoidCallback? onActivated,
});

/// One line at header scale: icon, title, detail. Short of room it drops
/// the title, then the detail, so it never overflows; the tooltip keeps both.
class const _ColumnHeaderActionButton({
  required final WorkbenchColumnHeaderAction action,
}) extends StatelessWidget {
  static const _iconSize = 12.0;
  static const _iconGap = 4.0;
  static const _padH = 7.0;
  static const _iconOnlyPadH = 4.0;
  static const _borderWidth = 1.0;

  /// Narrowest the button gets: its icon alone.
  static const iconOnlyWidth = _iconSize + _iconOnlyPadH * 2 + _borderWidth * 2;

  @override
  Widget build(BuildContext context) {
    final Color tint = action.onActivated == null
        ? EColors.textMuted
        : action.accent;
    return Tooltip(
      message: '${action.title} · ${action.detail}',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double textRoom =
              constraints.maxWidth -
              (_padH + _borderWidth) * 2 -
              _iconSize -
              _iconGap;
          final bool titleFits =
              _titleAndDetailSpan(
                tint,
                showsTitle: true,
              ).laidOutWidthIn(context) <=
              textRoom;
          final bool detailFits =
              _titleAndDetailSpan(
                tint,
                showsTitle: false,
              ).laidOutWidthIn(context) <=
              textRoom;
          return _pill(
            tint,
            showsText: titleFits || detailFits,
            child: titleFits || detailFits
                ? _iconBesideText(tint, showsTitle: titleFits)
                : Icon(action.icon, size: _iconSize, color: tint),
          );
        },
      ),
    );
  }

  TextSpan _titleAndDetailSpan(Color tint, {required bool showsTitle}) {
    final TextStyle titleStyle = _titleStyle(tint);
    return TextSpan(
      children: [
        if (showsTitle) TextSpan(text: '${action.title}  ', style: titleStyle),
        TextSpan(
          text: action.detail,
          style: titleStyle.copyWith(color: EColors.textMuted),
        ),
      ],
    );
  }

  TextStyle _titleStyle(Color tint) => EText.label.small.copyWith(
    color: tint,
    fontSize: ELayout.typeSize(11),
    height: 1.1,
  );

  Widget _pill(Color tint, {required bool showsText, required Widget child}) {
    return InkWell(
      onTap: action.onActivated,
      borderRadius: ELayout.borderRadiusPill,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.1),
          borderRadius: ELayout.borderRadiusPill,
          border: Border.all(
            color: tint.withValues(alpha: 0.35),
            width: _borderWidth,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: showsText ? _padH : _iconOnlyPadH,
            vertical: 3,
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _iconBesideText(Color tint, {required bool showsTitle}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(action.icon, size: _iconSize, color: tint),
        const SizedBox(width: _iconGap),
        Flexible(
          child: Text.rich(
            _titleAndDetailSpan(tint, showsTitle: showsTitle),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
