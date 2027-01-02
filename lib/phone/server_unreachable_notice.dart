import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'server_request_exception.dart';
import 'synced_workbench_data.dart';

extension ServerUnreachableCauseIcon on ServerUnreachableCause {
  IconData get icon => switch (this) {
    ServerUnreachableCause.homeServerNotReached => Icons.wifi_off_rounded,
    ServerUnreachableCause.macAway => Icons.laptop_mac_rounded,
    ServerUnreachableCause.workbenchRestarting => Icons.restart_alt_rounded,
    ServerUnreachableCause.workbenchNotRunning => Icons.power_off_rounded,
    ServerUnreachableCause.daemonPasswordRefused ||
    ServerUnreachableCause.homeServerPasswordRefused => Icons.key_off_rounded,
    ServerUnreachableCause.outcomeUnknown => Icons.help_outline_rounded,
    ServerUnreachableCause.connectionDropped ||
    ServerUnreachableCause.noAnswerInTime => Icons.sync_problem_rounded,
  };
}

/// Says which part between this device and the daemon is missing, and what to do
/// about it.
class const ServerUnreachableNotice({
  required final ServerUnreachableException unreachable,
  required final VoidCallback onRetry,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(ELayout.spaceLg),
      decoration: BoxDecoration(
        color: EColors.warningSoft,
        borderRadius: ELayout.borderRadiusMd,
        border: Border.all(color: EColors.warning.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _headline(),
          if (unreachable.explanation case final explanation?) ...[
            ELayout.vSpace.sm,
            Text(explanation, style: EText.body.medium),
          ],
          ELayout.vSpace.lg,
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }

  Widget _headline() {
    return Row(
      children: [
        Icon(unreachable.cause.icon, color: EColors.warning, size: 22),
        ELayout.hSpace.md,
        Expanded(
          child: Text(unreachable.cause.headline, style: EText.cardTitle),
        ),
      ],
    );
  }
}

/// Stands in for a screen's content until it has synced. It needs no button: the
/// screen fills in by itself.
class const NotSyncedYetNotice(final NotSyncedYet notSynced, {super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => EEmptyState(
    icon: Icons.cloud_sync_rounded,
    title: notSynced.isFirstSync
        ? 'Syncing for the first time'
        : 'Not reported yet',
    message: notSynced.isFirstSync
        ? 'What the Mac last reported is on its way from the home server.'
        : 'This shows once Workbench on the Mac has reported it.',
  );
}

/// Centered failure for a screen whose data did not load. An unreachable
/// Mac gets [ServerUnreachableNotice]; any other failure keeps the shared
/// [ELoadErrorView].
class const ServerLoadFailureView({
  required final String screenName,
  required final Object error,
  required final VoidCallback onRetry,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final Object failure = error;
    if (failure is NotSyncedYet) return NotSyncedYetNotice(failure);
    if (failure is! ServerUnreachableException) {
      return ELoadErrorView(
        screenName: screenName,
        error: failure,
        onRetry: onRetry,
      );
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(ELayout.spaceXl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ServerUnreachableNotice(
            unreachable: failure,
            onRetry: onRetry,
          ),
        ),
      ),
    );
  }
}
