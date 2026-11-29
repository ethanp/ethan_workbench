import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_domain_appearance.dart';
import 'local_run_key.dart';
import 'local_run_state.dart';

/// Clickable list of live local runs at the top of the Run pane.
class const LocalRunSwitcher({
  required final List<LocalRunState> sessions,
  required final LocalRunKey? selectedRunKey,
  required final ValueChanged<LocalRunKey> onSessionSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (sessions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ELayout.spaceMd,
        0,
        ELayout.spaceMd,
        ELayout.spaceMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < sessions.length; index++) ...[
            if (index > 0) ELayout.vSpace.sm,
            _RunningAppTile(
              runState: sessions[index],
              selected: sessions[index].runKey == selectedRunKey,
              onSelected: onSessionSelected,
            ),
          ],
        ],
      ),
    );
  }
}

class const _RunningAppTile({
  required final LocalRunState runState,
  required final bool selected,
  required final ValueChanged<LocalRunKey> onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final runKey = runState.runKey;
    final Color statusColor = runState.status.chipTone.foreground;
    return InkWell(
      key: runKey == null ? null : ValueKey(runKey.fileName),
      onTap: selected || runKey == null ? null : () => onSelected(runKey),
      borderRadius: ELayout.borderRadiusSm,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0x0DFFFFFF) : null,
          borderRadius: ELayout.borderRadiusSm,
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: statusColor,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: statusColor.withValues(alpha: 0.7),
                    blurRadius: 6,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      runState.projectName ?? 'App',
                      style: EText.label.medium.copyWith(
                        color: EColors.textPrimary,
                        fontSize: ELayout.typeSize(15),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (runState.deviceLabel != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      runState.deviceLabel!,
                      style: EText.caption.copyWith(color: EColors.textMuted),
                      maxLines: 1,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              runState.status.chipLabel,
              style: EText.caption.copyWith(color: statusColor),
              maxLines: 1,
            ),
          ],
        ),
      ),
    );
  }
}
