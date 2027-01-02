/// A report on the Mac that the daemon publishes to the home server, as the
/// `mac_status` row with this name for its id. The row holds the JSON that
/// [endpoint] answers, without [leftOut].
///
/// The Dashboard is not one: its copy is on the feedback service, which makes
/// phone alerts from it.
enum MacStatusKind({
  required final String endpoint,

  /// How [endpoint] is asked.
  final String method = 'GET',

  /// Posted to first, for a report whose [endpoint] answers what was last
  /// read.
  final String? rereadEndpoint,

  /// JSON keys, at any depth, that are never published: too large, or not for
  /// the home server to keep.
  final Set<String> leftOut = const {},

  /// JSON keys, at any depth, whose values move while nothing happens. They are
  /// published, but alone are no reason to publish again, so a row's may be as
  /// old as its `changed_at`.
  final Set<String> movesByItself = const {},

  /// JSON keys of lists sorted by something that [movesByItself].
  final Set<String> orderMovesByItself = const {},
}) {
  /// Icons are published as rows of their own, `project_icons`.
  projects(
    // `/projects` does not say which of them changed since their last deploy.
    endpoint: '/projects/evaluate-changes',
    method: 'POST',
    leftOut: {projectIconKey},
  ),
  deployQueue(
    endpoint: '/deploy/queue',
    leftOut: {'log'},
    movesByItself: {'queueWait'},
  ),
  localRuns(endpoint: '/runs', leftOut: {'log'}),
  agents(endpoint: '/agents'),
  plans(endpoint: '/plans'),
  backups(endpoint: '/backups'),
  slowChecks(
    endpoint: '/checks',
    // A week's figures shrink as its first runs pass out of the week.
    movesByItself: {
      'loadAverage',
      'testRunsNow',
      'weekMs',
      'wholeRuns',
      'overlappedRuns',
    },
    orderMovesByItself: {'ranked'},
  ),
  repos(
    endpoint: '/repos',
    rereadEndpoint: '/repos/recount',
    // Of the sessions in it, whose own kind is [agents].
    movesByItself: {'progress'},
  ),
  releaseTrain(
    endpoint: '/factory/release-train',
    movesByItself: _trainForecasts,
  ),
  heldCheckouts(endpoint: '/factory/held-checkouts'),
  factory(
    endpoint: '/factory',
    leftOut: {'vitalsHistory'},
    movesByItself: {
      ..._trainForecasts,
      'trainSeconds',
      'serverSeconds',
      'load',
      'power',
      'gpu',
      'freeDiskGB',
      'swapTotalGB',
      'testRunsAtOnce',
      'processCount',
      'cpuPercent',
      'memoryMB',
      // Of the temp files of test runs.
      'bytes',
      'notYetRemovedBytes',
    },
    orderMovesByItself: {'owners'},
  );

  static const projectIconKey = 'iconPngBase64';

  /// Seconds left and usual lengths, which are reckoned anew for the Mac's load
  /// at each reading.
  static const _trainForecasts = {
    'left',
    'range',
    'usualSeconds',
    'runningUsualSeconds',
    'nextUsualSeconds',
  };

  /// Null for a name no kind has.
  static MacStatusKind? named(Object? name) => values.asNameMap()[name];
}
