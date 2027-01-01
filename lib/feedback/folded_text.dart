import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';

/// [text] in full when it is short, else its first lines with a "Show all"
/// under them. Selectable only inside a selection, such as a page's.
class const FoldedText(
  final String text, {
  super.key,
  required final TextStyle style,
}) extends StatefulWidget {
  @override
  State<FoldedText> createState() => _FoldedTextState();
}

class _FoldedTextState() extends State<FoldedText> {
  static const _foldedLines = 6;

  bool _isUnfolded = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final measured = TextPainter(
        text: TextSpan(
          text: widget.text,
          style: DefaultTextStyle.of(context).style.merge(widget.style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: _foldedLines,
      )..layout(maxWidth: constraints.maxWidth);
      final bool isLong = measured.didExceedMaxLines;
      measured.dispose();
      if (!isLong) return Text(widget.text, style: widget.style);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.text,
            maxLines: _isUnfolded ? null : _foldedLines,
            overflow: _isUnfolded ? null : TextOverflow.ellipsis,
            style: widget.style,
          ),
          InkWell(
            onTap: () => setState(() => _isUnfolded = !_isUnfolded),
            child: Text(
              _isUnfolded ? 'Show less' : 'Show all',
              style: InboxText.rowTitle.copyWith(color: EColors.accentGlow),
            ),
          ),
        ],
      );
    },
  );
}
