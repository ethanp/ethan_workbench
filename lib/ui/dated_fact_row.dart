import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

/// One line under a screen's verdict: what, its value, and how long ago.
class const DatedFactRow({
  super.key,
  required final String name,

  /// Null shows [moment] as a day and time, or `Never`.
  final String? value,
  required final DateTime? moment,
}) extends StatelessWidget {
  String get _dayAndTime => moment == null
      ? 'Never'
      : '${moment!.relativeDayOrDate}, ${moment!.clockTime()}';

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minHeight: ELayout.typeSize(28)),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: EColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Text(
              name,
              style: EText.body.small.tertiary.copyWith(height: 1.4),
            ),
          ),
          Expanded(
            flex: 6,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value ?? _dayAndTime, style: EText.label.medium),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              moment?.relativeTimeAgo() ?? '',
              textAlign: TextAlign.end,
              style: EText.body.small.tertiary.copyWith(height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
