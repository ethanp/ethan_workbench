import 'package:clock/clock.dart';

import 'mac_status_kind.dart';

/// When a screen should read the Mac's status again, and how it asks the Mac
/// for news of it.
abstract interface class StatusUpdates {
  /// An event each time something of [kinds] may have changed, and also each
  /// time a deploy on record did, with [withDeployHistory]. [pollEvery] is for
  /// an app that has to look for itself.
  Stream<void> changes(
    Set<MacStatusKind> kinds, {
    bool withDeployHistory = false,
    required Duration pollEvery,
  });

  /// Has the Mac work [kinds] out now, for a pull to refresh. What it finds
  /// arrives as [changes]. Ends without an error when the Mac is out of reach,
  /// which the strip under every title says.
  Future<void> refresh(Set<MacStatusKind> kinds);

  /// From here until as many [stopShowing], the Mac is asked to keep [kinds]
  /// current, because a screen that shows them is open.
  void startShowing(Set<MacStatusKind> kinds);
  void stopShowing(Set<MacStatusKind> kinds);

  /// Whether the app itself has the Mac look for changes, and so knows when it
  /// last did.
  bool get readsFromMac;

  /// The moment that what is read now describes: the present, or when the Mac
  /// was last heard from. Times that run on screen are measured to it.
  DateTime get asOf;
}

/// For the Mac's own app, which reads each report from the daemon beside it.
class const StatusReadFromMac() implements StatusUpdates {
  @override
  Stream<void> changes(
    Set<MacStatusKind> kinds, {
    bool withDeployHistory = false,
    required Duration pollEvery,
  }) => Stream.periodic(pollEvery);

  @override
  Future<void> refresh(Set<MacStatusKind> kinds) async {}

  @override
  void startShowing(Set<MacStatusKind> kinds) {}

  @override
  void stopShowing(Set<MacStatusKind> kinds) {}

  @override
  bool get readsFromMac => true;

  @override
  DateTime get asOf => clock.now();
}
