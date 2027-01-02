import 'dart:async';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';

import 'feedback_reading.dart';
import 'received_feedback.dart';

const _log = ELogger('ReceivedFeedbackFeed');

/// What the feedback service last listed, read once for every screen that shows
/// it, so the Feedback tab's count and the Factory's stages cannot disagree.
///
/// Reads only while something listens: every few seconds, and as soon as this
/// app delivers feedback. Listeners are told of each answer and each failure.
class ReceivedFeedbackFeed(final FeedbackService service)
    extends ChangeNotifier {
  /// Often, since a session is stopped while it asks, and its progress is
  /// watched while it works.
  static const _timeBetweenLoads = Duration(seconds: 5);

  /// How long the server may go unanswered before it counts as out of reach: a
  /// phone changing networks or a server being updated is back sooner.
  static const _unansweredGracePeriod = Duration(minutes: 2);

  /// Failures further apart than this had no loads between them, as while the
  /// phone was asleep, so the time between says nothing about the server.
  static const _longestGapBetweenFailures = Duration(minutes: 1);

  Timer? _poll;
  StreamSubscription<void>? _deliveries;
  bool _isDisposed = false;

  /// Count loads, so a slow answer never replaces a later one.
  int _startedLoads = 0;
  int _answeredLoad = 0;

  List<ReceivedFeedback>? _received;
  DateTime? _lastAnsweredAt;
  Object? _loadError;

  /// The first and latest of the loads in a row that the server left
  /// unanswered. Null while it answers, a refusal included.
  DateTime? _unansweredSince;
  DateTime? _lastUnansweredAt;

  /// Null until the service first answers. A failed load keeps the last one.
  List<ReceivedFeedback>? get received => _received;

  /// When [received] was read.
  DateTime? get lastAnsweredAt => _lastAnsweredAt;

  /// Why the latest load failed, or null when it did not.
  Object? get loadError => _loadError;

  /// [loadError], left out while the server has gone unanswered for less than
  /// two minutes, which mostly passes by itself. Any other error counts at once.
  Object? get lastingLoadError {
    final DateTime? unansweredSince = _unansweredSince;
    if (unansweredSince == null) return _loadError;
    return _lastUnansweredAt!.difference(unansweredSince) <
            _unansweredGracePeriod
        ? null
        : _loadError;
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_poll != null) return;
    _poll = Timer.periodic(_timeBetweenLoads, (_) => unawaited(refresh()));
    _deliveries = service.delivered.listen((_) => unawaited(refresh()));
    unawaited(refresh());
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _stopReading();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _stopReading();
    super.dispose();
  }

  void _stopReading() {
    _poll?.cancel();
    _poll = null;
    unawaited(_deliveries?.cancel());
    _deliveries = null;
  }

  Future<void> refresh() async {
    final int load = ++_startedLoads;
    try {
      final List<ReceivedFeedback> answered = await service.fetchReceived();
      if (_isDisposed || load < _answeredLoad) return;
      _received = answered;
      _lastAnsweredAt = clock.now();
      _loadError = null;
      _unansweredSince = null;
    } catch (error, stackTrace) {
      _log.warn('Could not load feedback', error, stackTrace);
      if (_isDisposed || load < _answeredLoad) return;
      _loadError = error;
      _noteWhetherUnanswered(error);
    }
    _answeredLoad = load;
    notifyListeners();
  }

  void _noteWhetherUnanswered(Object error) {
    if (error is! FeedbackServiceUnreachable) {
      _unansweredSince = null;
      return;
    }
    final DateTime now = clock.now();
    if (_unansweredSince == null ||
        now.difference(_lastUnansweredAt!) > _longestGapBetweenFailures) {
      _unansweredSince = now;
    }
    _lastUnansweredAt = now;
  }
}
