import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Notice that the daemon exits once no deploy is left and no debug run is starting.
class const RestartAfterQueueTile() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ESurface(
      kind: ESurfaceKind.tinted,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Row(
        children: [
          const Icon(
            Icons.restart_alt_rounded,
            size: 16,
            color: EColors.accentGlow,
          ),
          ELayout.hSpace.sm,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Restart after queue',
                  style: EText.label.medium.copyWith(
                    color: EColors.textPrimary,
                    letterSpacing: 0.2,
                  ),
                ),
                Text(
                  'Daemon exits when idle',
                  style: EText.caption.copyWith(fontSize: ELayout.typeSize(11)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
