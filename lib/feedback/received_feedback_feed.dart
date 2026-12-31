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

  Timer? _poll;
  StreamSubscription<void>? _deliveries;
  bool _isDisposed = false;

  /// Count loads, so a slow answer never replaces a later one.
  int _startedLoads = 0;
  int _answeredLoad = 0;

  List<ReceivedFeedback>? _received;
  DateTime? _lastAnsweredAt;
  Object? _loadError;

  /// Null until the service first answers. A failed load keeps the last one.
  List<ReceivedFeedback>? get received => _received;

  /// When [received] was read.
  DateTime? get lastAnsweredAt => _lastAnsweredAt;

  /// Why the latest load failed, or null when it did not.
  Object? get loadError => _loadError;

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
    } catch (error, stackTrace) {
      _log.warn('Could not load feedback', error, stackTrace);
      if (_isDisposed || load < _answeredLoad) return;
      _loadError = error;
    }
    _answeredLoad = load;
    notifyListeners();
  }
}
