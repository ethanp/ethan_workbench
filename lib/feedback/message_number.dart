import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';

/// The number a message of the user's goes by, on its bubble in the
/// conversation and on the time strip. Hollow while no session has the message.
class const MessageNumber({
  super.key,
  required final int number,
  required final bool isAwaitingPickUp,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(
      minWidth: ELayout.typeSize(16),
      minHeight: ELayout.typeSize(16),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 3),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(ELayout.typeSize(8)),
      color: isAwaitingPickUp ? null : EColors.textPrimary,
      border: Border.all(color: EColors.textPrimary, width: 1.5),
    ),
    // Sized to the number: an alignment would stretch it across its row.
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Text(
        '$number',
        style: InboxText.sectionLabel.copyWith(
          letterSpacing: 0,
          height: 1,
          color: isAwaitingPickUp ? EColors.textPrimary : EColors.background,
        ),
      ),
    ),
  );
}
