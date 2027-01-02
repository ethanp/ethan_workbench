import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';
import 'campaign_button.dart';
import 'campaign_style.dart';

/// A win on a repo's list. Its number picks it, its words open its design doc.
class const WinRow({
  super.key,
  required final Win win,

  /// Its place on the list, from 1.
  required final int number,
  required final bool isPicked,
  required final VoidCallback onPickToggled,
  required final VoidCallback onOpened,

  /// Null while something else is being filed.
  required final VoidCallback? onFiled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Semantics(
        button: true,
        selected: isPicked,
        label: 'Pick $number',
        excludeSemantics: true,
        child: GestureDetector(
          key: ValueKey('pick ${win.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onPickToggled,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 5, 10, 5),
            child: Container(
              width: 27,
              height: 27,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isPicked ? EColors.accent : null,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isPicked ? EColors.accent : EColors.borderStrong,
                ),
              ),
              child: Text(
                '$number',
                textScaler: TextScaler.noScaling,
                style: CampaignText.body.copyWith(
                  color: isPicked ? Colors.white : EColors.textTertiary,
                  fontWeight: EText.emphasisWeight,
                ),
              ),
            ),
          ),
        ),
      ),
      Expanded(
        child: InkWell(
          onTap: onOpened,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(win.title, style: CampaignText.name),
                Text.rich(
                  TextSpan(
                    children: [
                      if (win.isNew)
                        const TextSpan(
                          text: 'New · ',
                          style: TextStyle(color: EColors.success),
                        ),
                      TextSpan(text: win.why),
                    ],
                  ),
                  style: CampaignText.note,
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(width: 6),
      CampaignButton.link(label: 'File', onPressed: onFiled),
    ],
  );
}

/// A win that was filed: its words open its design doc, and where it stands
/// opens the feedback.
class const FiledWinRow({
  super.key,
  required final Win win,
  required final VoidCallback onOpened,
  required final VoidCallback onFeedbackSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: InkWell(
          onTap: onOpened,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Text(
              win.title,
              style: CampaignText.body.copyWith(color: EColors.textTertiary),
            ),
          ),
        ),
      ),
      const SizedBox(width: 6),
      TextButton(
        style: TextButton.styleFrom(
          foregroundColor: win.filedState!.color,
          textStyle: CampaignText.name,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          minimumSize: const Size(0, 28),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onFeedbackSelected,
        child: Text('${win.filedState!.said} ›'),
      ),
    ],
  );
}
