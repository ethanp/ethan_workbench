import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'deploy_http_client.dart';

/// Says why the Mac's server did not answer and what to do about it: the Mac
/// is asleep or off, off this network, or on with Workbench not running.
///
/// With [onRetry], a Try again button sits under the explanation. Without it
/// (sign-in), the screen's own button is already the retry.
class const ServerUnreachableNotice({
  required final ServerUnreachableException unreachable,
  final VoidCallback? onRetry,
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
          ELayout.vSpace.sm,
          Text(_whatToDo, style: EText.body.medium),
          if (onRetry != null) ...[
            ELayout.vSpace.lg,
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    );
  }

  Widget _headline() {
    return Row(
      children: [
        Icon(_icon, color: EColors.warning, size: 22),
        ELayout.hSpace.md,
        Expanded(child: Text(unreachable.message, style: EText.cardTitle)),
      ],
    );
  }

  IconData get _icon => switch (unreachable.cause) {
    ServerUnreachableCause.workbenchNotRunning => Icons.power_off_rounded,
    ServerUnreachableCause.macNotFound ||
    ServerUnreachableCause.connectionDropped => Icons.laptop_mac_rounded,
    ServerUnreachableCause.workbenchRestarting => Icons.restart_alt_rounded,
  };

  String get _whatToDo {
    final Uri address = unreachable.address;
    return switch (unreachable.cause) {
      ServerUnreachableCause.workbenchNotRunning =>
        unreachable.isOnThisMac
            ? 'Nothing is listening at ${address.authority}. Start the '
                  'daemon with scripts/workbench daemon install.'
            : 'The Mac is on, but nothing is listening at '
                  '${address.authority}. Open Workbench on the Mac, then try '
                  'again.',
      ServerUnreachableCause.macNotFound =>
        unreachable.isOnThisMac
            ? 'Nothing answered at ${address.authority}.'
            : unreachable.triedTailscale
            ? "The Mac didn't answer at home or over Tailscale. It is "
                  'probably asleep or off, or Tailscale is off on this phone '
                  'or on the Mac.'
            : "${address.host} didn't answer. It is probably asleep or off, "
                  'or this phone is on a different Wi-Fi network. Wake the '
                  'Mac and open Workbench, then try again.',
      ServerUnreachableCause.connectionDropped =>
        'Workbench on the Mac may have restarted. Try again.',
      ServerUnreachableCause.workbenchRestarting =>
        'It was just installed there and should be back within a minute or '
            'so. Then try again.',
    };
  }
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
