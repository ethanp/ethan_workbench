import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'deploy_http_client.dart';

/// Puts an amber strip under every screen's title while this device gets no
/// answer from the MacBook's Workbench. It clears itself once a request gets
/// through.
class const MacUnreachableStrip({
  required final ValueListenable<ServerUnreachableCause?> whyMacIsUnreachable,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return EShellNotice(
      notice: ValueListenableBuilder<ServerUnreachableCause?>(
        valueListenable: whyMacIsUnreachable,
        builder: (context, cause, _) => switch (cause?.stripMessage) {
          final String message => _strip(message),
          null => const SizedBox.shrink(),
        },
      ),
      child: child,
    );
  }

  Widget _strip(String message) {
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
              const WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(
                  Icons.wifi_off_rounded,
                  size: 16,
                  color: Colors.black,
                ),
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
