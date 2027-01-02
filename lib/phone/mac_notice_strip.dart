import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../version_skew/version_skew_watch.dart';
import 'server_request_exception.dart';
import 'server_unreachable_notice.dart';

/// Puts an amber strip under every screen's title while this device gets no
/// answer from the MacBook's Workbench, naming the part that is missing, or
/// while something is not shown because the programs are of different versions.
/// It clears itself once a request gets through, and once the versions are the
/// same.
class const MacNoticeStrip({
  /// Null on the Mac itself, whose screens say it.
  final ValueListenable<ServerUnreachableException?>? whyMacIsUnreachable,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ValueListenable<VersionSkew?> skew = VersionSkewWatch.ofThisApp.shown;
    return EShellNotice(
      notice: ListenableBuilder(
        listenable: Listenable.merge([whyMacIsUnreachable, skew]),
        // One strip at a time: nothing read is on its way while the Mac is out
        // of reach.
        builder: (context, _) => switch ((
          whyMacIsUnreachable?.value,
          skew.value,
        )) {
          (final unreachable?, _) => _strip(
            unreachable.message,
            unreachable.cause.icon,
          ),
          (_, final skew?) => _strip(skew.notice, Icons.system_update_rounded),
          _ => const SizedBox.shrink(),
        },
      ),
      child: child,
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
