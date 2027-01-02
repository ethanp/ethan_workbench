import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../mac_status/mac_status_kind.dart';
import '../mac_status/status_updates.dart';
import 'last_known_status.dart';

/// Tells everything under it whether the Mac can be reached. Without one, as in
/// the Mac's own app, it can.
class const MacPresence({
  required ValueListenable<LastKnownStatus?> lastKnownStatus,
  required super.child,
  super.key,
}) extends InheritedNotifier<ValueListenable<LastKnownStatus?>> {
  this : super(notifier: lastKnownStatus);

  static LastKnownStatus? _of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<MacPresence>()
      ?.notifier
      ?.value;

  /// Why what needs the Mac cannot be done now; null when it can.
  static String? whyAway(BuildContext context) => switch (_of(context)) {
    final away? when away.isMacAway => away.reason,
    _ => null,
  };

  /// Whether what was running is only known to have been, at [timeShown].
  static bool isAway(BuildContext context) => whyAway(context) != null;

  /// [action] for a row that says something worth reading, and so does not look
  /// disabled as a [NeedsMac] does: while the Mac is away it says why instead.
  static VoidCallback askingMac(BuildContext context, VoidCallback action) =>
      switch (whyAway(context)) {
        null => action,
        final String whyAway => () => context.textSnackBar(whyAway),
      };

  /// The moment that the status on screen describes, which times that run are
  /// measured to.
  static DateTime timeShown(BuildContext context) =>
      _of(context)?.asOf ?? clock.now();
}

/// A control that the Mac has to carry out. While the Mac is away it looks
/// disabled, and pressing it says why.
class const NeedsMac({required final Widget child, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final String? whyAway = MacPresence.whyAway(context);
    // The same tree either way, so that what is inside keeps its state.
    return GestureDetector(
      behavior: whyAway == null
          ? HitTestBehavior.deferToChild
          : HitTestBehavior.opaque,
      onTap: whyAway == null ? null : () => context.textSnackBar(whyAway),
      child: AbsorbPointer(
        absorbing: whyAway != null,
        child: Opacity(opacity: whyAway == null ? 1 : 0.4, child: child),
      ),
    );
  }
}

/// Marks [child] as a screen that shows [kinds] of the Mac's status, so that
/// the Mac is asked for them for as long as it is the one in front.
class const ShowsMacStatus({
  required final StatusUpdates statusUpdates,
  required final Set<MacStatusKind> kinds,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<ShowsMacStatus> createState() => _ShowsMacStatusState();
}

class _ShowsMacStatusState() extends State<ShowsMacStatus> {
  /// What [StatusUpdates.startShowing] was last told; empty while covered by
  /// another screen or behind another tab, where Flutter stops animations.
  Set<MacStatusKind> _shown = const {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tellWhatIsShown();
  }

  @override
  void didUpdateWidget(ShowsMacStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    _tellWhatIsShown();
  }

  void _tellWhatIsShown() {
    final Set<MacStatusKind> kinds = TickerMode.valuesOf(context).enabled
        ? widget.kinds
        : const {};
    final Set<MacStatusKind> added = kinds.difference(_shown);
    final Set<MacStatusKind> gone = _shown.difference(kinds);
    _shown = kinds;
    if (added.isNotEmpty) widget.statusUpdates.startShowing(added);
    if (gone.isNotEmpty) widget.statusUpdates.stopShowing(gone);
  }

  @override
  void dispose() {
    if (_shown.isNotEmpty) widget.statusUpdates.stopShowing(_shown);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
