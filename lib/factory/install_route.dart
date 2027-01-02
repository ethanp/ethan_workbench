import 'factory_timeline.dart';

/// How one install came to its device: from the feedback it brought, through
/// the release trains that carried that, to [deploy].
class const InstallRoute({
  required final TimelineDeploy deploy,

  /// The latest first. More than one when a train found the app still waiting
  /// in the deploy queue for the train before it; none when no train asked for
  /// the install.
  required final List<RouteTrain> trains,

  /// The same app's installs on other devices, off the same trains.
  required final List<TimelineDeploy> onOtherDevices,
}) {
  int get itemCount =>
      trains.fold(0, (count, train) => count + train.brought.length);

  /// Whether [bar] is one of its trains, or a session that shipped what it
  /// brought.
  bool passes(TimelineBar bar) => trains.any(
    (routed) =>
        routed.train == bar ||
        routed.brought.any((item) => item.carried?.session == bar),
  );
}

/// A release train on an [InstallRoute].
class const RouteTrain({
  required final TimelineBar train,

  /// What the install brought off this train, the latest worked on first.
  required final List<RouteItem> brought,

  /// What else was aboard.
  required final List<TimelineItem> others,
});

/// An item on an [InstallRoute].
class const RouteItem({
  required final TimelineItem item,

  /// The stretch in a bay it left from; null when that is not on record.
  required final CarriedSession? carried,
}) {
  /// When work on it began, as far as that is known.
  DateTime get startedAt =>
      carried?.session.startedAt ??
      item.feedback.startedAt ??
      item.feedback.sentAt;
}
