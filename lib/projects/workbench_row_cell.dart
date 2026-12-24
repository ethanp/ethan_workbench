import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// One target in a project list column: a platform to deploy to, a device
/// to run on, the repo to commit. Its icon names the target, at the
/// leading edge of every cell so icons line up down a column. It draws
/// exactly the text it is given, in its column's width; the column decides
/// what to leave out at the row's level of detail, and sizes itself with
/// [widthFor] so that text always fits.
class const WorkbenchRowCell({
  required final IconData icon,

  /// Tints the icon and [title].
  required final Color accent,

  /// Everything the cell stands for (`Deploy to iPhone · 20h ago ·
  /// Changed`), including what it leaves out.
  required final String tooltip,

  /// Null disables the cell.
  required final VoidCallback? onActivated,

  /// Names the target beside the icon (`iPhone`, `Commit`).
  final String? title,

  /// Room [title] takes before [value], so the values of a column's cells
  /// start at one x. Null sizes it to the title.
  final double? titleWidth,

  /// Muted value after the title (`7h ago`, `10.8k`). Its spans may carry
  /// their own colors (`+12 / -3`).
  final InlineSpan? value,

  /// Word at the trailing edge, in [statusTone] (`Changed`).
  final String? statusWord,
  final EStatusTone? statusTone,

  /// Fills the cell: its target needs a look or is busy. Calm statuses
  /// (`Current`) leave the cell plain.
  final EStatusTone? tint,

  /// A control at the trailing edge, in a room every cell of its column
  /// keeps (a live run's stop).
  final Widget? trailingControl,

  /// Puts [value] on a second line, for a cell with [twoLineHeightFor].
  final bool valueUnderTitle = false,
}) extends StatelessWidget {
  /// Inside each edge, before the icon and after the trailing part.
  static double get contentInset => ELayout.typeSize(6);
  static double get _iconSize => ELayout.typeSize(13) * touchTextScale;

  /// How much larger the list sets its text and glyphs on the phone, where
  /// every action is a full touch target that small type gets lost in.
  static double get touchTextScale =>
      defaultTargetPlatform == TargetPlatform.iOS ? 1.25 : 1;
  static double get _iconGap => ELayout.typeSize(5);
  static double get _partGap => ELayout.typeSize(6);
  static double get _radius => ELayout.typeSize(5);

  /// Material's padded interaction policy applies to touch targets
  /// independently of viewport width and text scale.
  static double minimumTargetOf(BuildContext context) =>
      Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded
      ? kMinInteractiveDimension
      : 0;

  /// Size of the glyph inside the stop target.
  static double get trailingControlSize =>
      ELayout.typeSize(14) * touchTextScale;

  static TextStyle get _valueStyle => EText.label.small.copyWith(
    fontSize: EText.label.small.fontSize! * touchTextScale,
    color: EColors.textTertiary,
    height: 1.15,
    letterSpacing: 0.1,
  );

  static TextStyle get _titleStyle =>
      _valueStyle.copyWith(fontWeight: FontWeight.w600);

  static TextStyle get _statusStyle =>
      _valueStyle.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.2);

  /// Height of every cell: one line of text with a little room above and
  /// below. Cells stack in their columns, so this sets a row's rhythm.
  static double heightFor(TextScaler textScaler) => math
      .max(
        ELayout.typeSize(22),
        textScaler.scale(_valueStyle.fontSize!) * _valueStyle.height! +
            ELayout.typeSize(6),
      )
      .ceilToDouble();

  /// The widest of [titles], the room a column's cells give their titles.
  static double titleWidthFor(
    Iterable<String> titles, {
    required TextScaler textScaler,
  }) => titles
      .widestLaidOutWidth(_titleStyle, textScaler: textScaler)
      .ceilToDouble();

  /// Narrowest cell that fits the widest of [titles], then of [values],
  /// then of [statusWords], and a [trailingControl] when [hasTrailingControl].
  /// Empty lists leave those parts out.
  static double widthFor({
    required TextScaler textScaler,
    Iterable<String> titles = const [],
    Iterable<String> values = const [],
    Iterable<String> statusWords = const [],
    bool hasTrailingControl = false,
    double minimumTargetSize = 0,
  }) {
    final double titleWidth = titleWidthFor(titles, textScaler: textScaler);
    final double valueWidth = values.widestLaidOutWidth(
      _valueStyle,
      textScaler: textScaler,
    );
    final double statusWidth = statusWords.widestLaidOutWidth(
      _statusStyle,
      textScaler: textScaler,
    );
    final List<double> parts = [
      if (titleWidth > 0) titleWidth,
      if (valueWidth > 0) valueWidth,
    ];
    var width = contentInset * 2 + _iconSize;
    if (parts.isNotEmpty) {
      width += _iconGap + parts.reduce((sum, part) => sum + _partGap + part);
    }
    if (statusWidth > 0) width += _partGap + statusWidth;
    width = math.max(width, minimumTargetSize);
    if (hasTrailingControl) {
      width += _partGap + math.max(trailingControlSize, minimumTargetSize);
    }
    return width.ceilToDouble();
  }

  /// Height of a cell with its [valueUnderTitle].
  static double twoLineHeightFor(TextScaler textScaler) =>
      heightFor(textScaler) * 2 - ELayout.typeSize(4);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: _fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onActivated,
          splashColor: accent.withValues(alpha: 0.14),
          highlightColor: accent.withValues(alpha: 0.06),
          hoverColor: accent.withValues(alpha: 0.08),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: contentInset),
            child: valueUnderTitle
                ? _iconThenTitleOverValue()
                : _iconThenText(minimumTargetOf(context)),
          ),
        ),
      ),
    );
  }

  Color get _fill {
    if (onActivated == null) return Colors.transparent;
    final EStatusTone? cellTint = tint;
    if (cellTint != null) return cellTint.foreground.withValues(alpha: 0.15);
    return Colors.white.withValues(alpha: 0.045);
  }

  Color get _iconColor {
    if (onActivated == null) return accent.withValues(alpha: 0.4);
    return accent;
  }

  /// Icon, title, value; the status word and control at the trailing edge.
  /// Whatever comes last before the trailing parts takes the slack, so
  /// those stay at the edge whichever parts the cell shows.
  Widget _iconThenText(double minimumTargetSize) {
    final String? cellTitle = title;
    final InlineSpan? cellValue = value;
    final String? word = statusWord;
    final EStatusTone? wordTone = statusTone;
    return Row(
      children: [
        Icon(icon, size: _iconSize, color: _iconColor),
        if (cellTitle != null) ...[
          SizedBox(width: _iconGap),
          if (cellValue == null)
            Expanded(child: _titleText(cellTitle))
          else
            SizedBox(width: titleWidth, child: _titleText(cellTitle)),
        ],
        if (cellValue != null) ...[
          SizedBox(width: cellTitle == null ? _iconGap : _partGap),
          Expanded(
            child: Text.rich(
              cellValue,
              style: _valueStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
        if (cellTitle == null && cellValue == null) const Spacer(),
        if (word != null && wordTone != null) ...[
          SizedBox(width: _partGap),
          Text(
            word,
            maxLines: 1,
            style: _statusStyle.copyWith(
              color: Color.lerp(wordTone.foreground, EColors.textMuted, 0.2),
            ),
          ),
        ],
        if (trailingControl != null) ...[
          SizedBox(width: _partGap),
          SizedBox.square(
            dimension: math.max(minimumTargetSize, trailingControlSize),
            child: trailingControl,
          ),
        ],
      ],
    );
  }

  Widget _iconThenTitleOverValue() => Row(
    children: [
      Icon(icon, size: _iconSize, color: _iconColor),
      SizedBox(width: _iconGap),
      Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _titleText(title!),
              Text.rich(value!, style: _valueStyle, maxLines: 1),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _titleText(String cellTitle) => Text(
    cellTitle,
    style: _titleStyle.copyWith(color: _iconColor),
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
  );
}
