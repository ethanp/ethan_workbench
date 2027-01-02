import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';

/// The daemon did not do what it was asked. [message] is plain enough to show.
class const ServerRequestException(
  final String message, {
  final int? statusCode,
}) implements Exception {
  @override
  String toString() => message;

  bool get isNotFound => statusCode == 404;
}

/// Why the daemon gave no whole answer.
enum ServerUnreachableCause({
  required final String headline,
  required final String? nextStep,

  /// Whether the strip under every title says so while this is the latest
  /// finding. Not when the failure alone does not show that the Mac is out of
  /// reach: iOS also drops connections when the app is suspended, so the next
  /// request decides.
  required final bool showsInStrip,
}) {
  homeServerNotReached(
    headline: "Can't reach the home server.",
    nextStep: 'Away from home, check that Tailscale is on.',
    showsInStrip: true,
  ),

  /// The home server answered and has no connection from the Mac.
  macAway(
    headline: 'The MacBook is asleep or offline.',
    nextStep: null,
    showsInStrip: true,
  ),
  workbenchRestarting(
    headline: 'Workbench on the Mac is restarting.',
    nextStep: null,
    showsInStrip: true,
  ),

  /// Only the Mac's own app finds this: nothing listens on the daemon's port.
  workbenchNotRunning(
    headline: "Workbench's daemon isn't running.",
    nextStep: 'Start it with scripts/workbench daemon install.',
    showsInStrip: true,
  ),

  /// The app holds the passwords it was built with.
  daemonPasswordRefused(
    headline: 'The phone and the Mac have different passwords.',
    nextStep: 'The phone app needs to be installed again.',
    showsInStrip: true,
  ),
  homeServerPasswordRefused(
    headline: 'The phone and the home server have different passwords.',
    nextStep: 'The phone app needs to be installed again.',
    showsInStrip: true,
  ),

  /// A command was sent, and then the connection was lost.
  outcomeUnknown(
    headline: 'The connection was lost before the Mac answered.',
    nextStep: 'Whether this was done is not known.',
    showsInStrip: false,
  ),

  /// As [outcomeUnknown], for a request that changes nothing.
  connectionDropped(
    headline: 'The connection to the Mac was lost.',
    nextStep: 'Try again.',
    showsInStrip: false,
  ),
  noAnswerInTime(
    headline: 'The Mac took too long to answer.',
    nextStep: 'Try again.',
    showsInStrip: false,
  );

  /// Whether the daemon may have been given the request.
  bool get mayHaveReachedMac => !showsInStrip;
}

/// The daemon could not be reached. Its [message] is the whole explanation;
/// screens that know this type lay it out as a [ServerUnreachableNotice].
class ServerUnreachableException({
  required final ServerUnreachableCause cause,

  /// When the home server last heard from the Mac, where it says so.
  final DateTime? lastSeenAt,
}) extends ServerRequestException {
  this : super([cause.headline, ?_explanationOf(cause, lastSeenAt)].join(' '));

  /// What follows the headline: what to do, or when the Mac was last seen.
  final String? explanation = _explanationOf(cause, lastSeenAt);

  static String? _explanationOf(
    ServerUnreachableCause cause,
    DateTime? lastSeenAt,
  ) {
    if (cause != ServerUnreachableCause.macAway || lastSeenAt == null) {
      return cause.nextStep;
    }
    final int minutes = clock.now().difference(lastSeenAt).inMinutes;
    final String ago = minutes >= 1 && minutes < 60
        ? '$minutes min ago'
        : lastSeenAt.relativeTimeAgo();
    return 'Last seen $ago.';
  }
}
