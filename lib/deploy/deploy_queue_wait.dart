import '../version_skew/known_names.dart';

/// What keeps a queued deploy from beginning.
enum DeployWaitCause() {
  /// Its turn: every deploy worker it could use is taken.
  worker(),

  /// Another session's unfinished changes.
  hold(),

  /// Something else is building the app.
  buildLock(),

  /// A migration or server deploy the app depends on has not succeeded.
  serverStep(),
}

/// How long one deploy has waited in the queue, by what it waited on.
class const DeployQueueWait({
  final Map<DeployWaitCause, Duration> waited = const {},

  /// What it waits on now; null before it is first looked at and once it has
  /// begun.
  final DeployWaitCause? cause,

  /// Since when it has waited on [cause].
  final DateTime? since,
}) {
  factory fromJson(Map<String, dynamic> json) => DeployQueueWait(
    waited: {
      for (final cause in DeployWaitCause.values)
        if (json['${cause.name}Ms'] case final int milliseconds)
          cause: Duration(milliseconds: milliseconds),
    },
    cause: DeployWaitCause.values.namedOrNull(json['cause']),
    since: DateTime.tryParse(json['since'] as String? ?? ''),
  );

  Duration waitedOn(DeployWaitCause cause) => waited[cause] ?? Duration.zero;

  /// Books the time up to [now] on [cause] and waits on [next] from then. The
  /// first time, the wait since [enqueuedAt] counts as on [next].
  DeployQueueWait turnedTo(
    DeployWaitCause? next, {
    required DateTime now,
    required DateTime enqueuedAt,
  }) {
    final DeployWaitCause? booked = cause;
    final DateTime? bookedFrom = since;
    if (booked == null || bookedFrom == null) {
      return DeployQueueWait(waited: waited, cause: next, since: enqueuedAt);
    }
    return DeployQueueWait(
      waited: {
        ...waited,
        booked: waitedOn(booked) + now.difference(bookedFrom),
      },
      cause: next,
      since: now,
    );
  }

  Map<String, dynamic> toJson() => {
    for (final MapEntry(key: cause, value: duration) in waited.entries)
      '${cause.name}Ms': duration.inMilliseconds,
    'cause': ?cause?.name,
    'since': ?since?.toIso8601String(),
  };
}
