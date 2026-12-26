import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Puts an amber strip under every screen's title while the MacBook is not
/// answering. It clears itself once a request gets through.
class const MacOfflineNotice({
  required final ValueListenable<bool> isMacOffline,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  static const message = 'MacBook went offline · reconnecting';

  @override
  Widget build(BuildContext context) {
    return EShellNotice(
      notice: ValueListenableBuilder<bool>(
        valueListenable: isMacOffline,
        builder: (context, offline, _) =>
            offline ? _strip() : const SizedBox.shrink(),
      ),
      child: child,
    );
  }

  Widget _strip() {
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
              const TextSpan(text: message),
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
