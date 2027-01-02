import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../version_skew/version_skew_watch.dart';
import 'last_known_status.dart';
import 'mac_presence.dart';
import 'server_unreachable_notice.dart';

/// Puts an amber strip under every screen's title while the phone shows what was
/// last known, with how old that is and which part is missing, or while
/// something is not shown because the programs are of different versions. It
/// clears itself once what is shown is current, and once the versions are the
/// same. Everything under it can ask [MacPresence] whether the Mac is away.
class const MacNoticeStrip({
  /// Null on the Mac itself, whose screens say what is missing.
  final ValueListenable<LastKnownStatus?>? lastKnownStatus,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ValueListenable<VersionSkew?> skew = VersionSkewWatch.ofThisApp.shown;
    final ValueListenable<LastKnownStatus?>? lastKnown = lastKnownStatus;
    return EShellNotice(
      notice: ListenableBuilder(
        listenable: Listenable.merge([lastKnown, skew]),
        // One strip at a time: nothing read is on its way while the Mac is out
        // of reach.
        builder: (context, _) => switch ((lastKnown?.value, skew.value)) {
          (final lastKnown?, _) => _strip(
            lastKnown.line,
            lastKnown.whyMacIsUnreachable?.icon ?? Icons.sync_problem_rounded,
          ),
          (_, final skew?) => _strip(skew.notice, Icons.system_update_rounded),
          _ => const SizedBox.shrink(),
        },
      ),
      child: lastKnown == null
          ? child
          : MacPresence(lastKnownStatus: lastKnown, child: child),
    );
  }

  Widget _strip(String message, IconData icon) {
    return ColoredBox(
      color: EColors.warning,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ELayout.spaceMd,
          vertical: ELayout.spaceSm,
        ),
        // The icon is part of the sentence, so it stays with the words when
        // they wrap.
        child: Text.rich(
          TextSpan(
            children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(icon, size: 16, color: Colors.black),
              ),
              WidgetSpan(child: ELayout.hSpace.sm),
              TextSpan(text: message),
            ],
          ),
          textAlign: TextAlign.center,
          style: EText.body.medium.copyWith(
            color: Colors.black,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
