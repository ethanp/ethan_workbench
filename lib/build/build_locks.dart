import 'dart:async';

import 'package:ethan_utils/ethan_utils.dart';

import 'build_lock_key.dart';

enum BuildPurpose({required final String label}) {
  deploy(label: 'deploy'),
  localRun(label: 'local run'),
}

/// One request for a [BuildLockKey]'s build lock: waiting in line, then
/// holding it, until [release].
class BuildClaim._({
  required final BuildLockKey key,
  required final BuildPurpose purpose,
  required final String requestedBy,
  required final DateTime requestedAt,
  required final void Function(BuildClaim claim) _onRelease,
}) {
  final Completer<bool> _heldOrWithdrawn = Completer<bool>();
  DateTime? _heldSince;
  bool _released = false;

  DateTime? get heldSince => _heldSince;

  /// True from the moment this claim holds the lock until [release].
  bool get isHeld => _heldSince != null && !_released;

  /// Completes with true once this claim holds the lock, or with false when
  /// it was released while still waiting.
  Future<bool> waitUntilHeld() => _heldOrWithdrawn.future;

  /// Leaves the line, or gives the lock to the next claim in it. Safe to call
  /// again.
  void release() => _onRelease(this);

  /// `deploy for Claude session “Fix sleep chart”`.
  String get description => '${purpose.label} for $requestedBy';

  Map<String, dynamic> toJson() => {
    'purpose': purpose.name,
    'requestedBy': requestedBy,
    'description': description,
    'requestedAt': requestedAt.toIso8601String(),
    'heldSince': _heldSince?.toIso8601String(),
  };

  void _becomeHolder() {
    _heldSince = DateTime.now();
    _heldOrWithdrawn.complete(true);
  }

  void _leaveLine() {
    _released = true;
    if (!_heldOrWithdrawn.isCompleted) _heldOrWithdrawn.complete(false);
  }
}

/// A build lock that someone holds or waits for.
class const BuildLockStatus({
  required final BuildLockKey key,
  required final BuildClaim holder,
  required final List<BuildClaim> waiting,
}) {
  Map<String, dynamic> toJson() => {
    'projectId': key.projectId,
    'platform': key.platform.name,
    'label': key.label,
    'holder': holder.toJson(),
    'waiting': waiting.mapL((claim) => claim.toJson()),
  };
}

/// One lock per [BuildLockKey], granted first come, first served, so two
/// builds never write the same build directory at once.
///
/// Deploys hold it for the whole deploy. A local run holds it from start
/// until the app is up (hot reload and restart do not build). The daemon owns
/// the one instance; the lock lives in memory and is gone when it restarts.
class BuildLocks() {
  final Map<BuildLockKey, List<BuildClaim>> _claimsByKey = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Fires whenever a lock is taken, handed on, or given up.
  Stream<void> get changes => _changes.stream;

  BuildClaim? holderOf(BuildLockKey key) => _claimsByKey[key]?.firstOrNull;

  bool isAvailable(BuildLockKey key) => holderOf(key) == null;

  /// Every lock that is held, with who holds it and who waits.
  List<BuildLockStatus> get statuses => [
    for (final MapEntry(:key, value: claims) in _claimsByKey.entries)
      BuildLockStatus(
        key: key,
        holder: claims.first,
        waiting: claims.skip(1).toList(),
      ),
  ];

  /// Joins the line for [key]'s lock. The claim holds it at once when nobody
  /// does; otherwise await [BuildClaim.waitUntilHeld].
  BuildClaim request({
    required BuildLockKey key,
    required BuildPurpose purpose,
    required String requestedBy,
  }) {
    final BuildClaim claim = BuildClaim._(
      key: key,
      purpose: purpose,
      requestedBy: requestedBy,
      requestedAt: DateTime.now(),
      onRelease: _release,
    );
    final List<BuildClaim> line = _claimsByKey.putIfAbsent(key, () => []);
    line.add(claim);
    if (line.length == 1) claim._becomeHolder();
    _changes.add(null);
    return claim;
  }

  /// A log line for a claim that is not holding yet: who holds the lock and
  /// how many are ahead.
  String waitingNotice(BuildClaim claim) {
    final List<BuildClaim> line = _claimsByKey[claim.key] ?? const [];
    final BuildClaim? holder = line.firstOrNull;
    if (holder == null || identical(holder, claim)) {
      return 'Holding the ${claim.key.label} build lock.\n';
    }
    final int claimsAhead = line.indexOf(claim) - 1;
    return 'Waiting for the ${claim.key.label} build lock, held by '
        '${holder.description} for '
        '${DateTime.now().difference(holder.heldSince!).formattedElapsed}'
        '${claimsAhead > 0 ? ' ($claimsAhead more waiting ahead)' : ''}.\n';
  }

  void _release(BuildClaim claim) {
    final List<BuildClaim>? line = _claimsByKey[claim.key];
    if (line == null) return;
    final int position = line.indexOf(claim);
    if (position < 0) return;
    line.removeAt(position);
    claim._leaveLine();
    if (line.isEmpty) {
      _claimsByKey.remove(claim.key);
    } else if (position == 0) {
      line.first._becomeHolder();
    }
    _changes.add(null);
  }
}
