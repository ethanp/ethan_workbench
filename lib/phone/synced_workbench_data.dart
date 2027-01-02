import 'package:flutter/foundation.dart';

import '../mac_status/mac_status_kind.dart';
import '../sync/deploy_history.dart';
import 'server_request_exception.dart';

/// A kind's report as the Mac last published it.
class const PublishedStatus({
  required final Map<String, dynamic> report,

  /// When the Mac wrote it. Not when it was last found to be still true: that
  /// writes nothing.
  required final DateTime changedAt,
});

/// What of the synced tables changed.
class const SyncedChange({
  final Set<MacStatusKind> kinds = const {},
  final bool inDeployHistory = false,
});

/// The phone's copy of what the Mac publishes to the home server. It is only
/// ever read: the Mac's daemon is what writes it.
abstract interface class SyncedWorkbenchData {
  /// Whether everything published has come down once, on this phone, ever.
  bool get hasSynced;

  /// Connected to the home server's sync.
  ValueListenable<bool> get isConnected;

  /// Connected, and holding all that the home server had to send.
  ValueListenable<bool> get isCaughtUp;

  /// What changed, also once [hasSynced] becomes true. May say so of more than
  /// did.
  Stream<SyncedChange> get changes;

  /// Null when the Mac has not published [kind], or it has not come down yet.
  Future<PublishedStatus?> published(MacStatusKind kind);

  /// By project id. The same bytes are the same object until they change.
  Future<Map<String, Uint8List>> projectIcons();

  DeployHistory get deployHistory;

  Future<void> close();
}

/// Something the phone shows from [SyncedWorkbenchData] is not there.
class NotSyncedYet({required final bool isFirstSync})
    extends ServerRequestException {
  this
    : super(
        isFirstSync
            ? 'Syncing for the first time. What the Mac last reported is on '
                  'its way from the home server.'
            : 'The Mac has not reported this yet.',
      );
}
