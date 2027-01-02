import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'server_request_exception.dart';
import 'server_unreachable_notice.dart';

/// Puts an amber strip under every screen's title while this device gets no
/// answer from the MacBook's Workbench, naming the part that is missing. It
/// clears itself once a request gets through.
class const MacUnreachableStrip({
  required final ValueListenable<ServerUnreachableException?>
  whyMacIsUnreachable,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return EShellNotice(
      notice: ValueListenableBuilder<ServerUnreachableException?>(
        valueListenable: whyMacIsUnreachable,
        builder: (context, unreachable, _) => unreachable == null
            ? const SizedBox.shrink()
            : _strip(unreachable.message, unreachable.cause.icon),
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
