import 'dart:async';

/// What the user has sent for a session to act on, counted so that whoever
/// starts sessions can wait for the next one instead of asking over and over.
class Arrivals() {
  // Not from zero: after a restart, a waiter's old count must not match.
  int _count = DateTime.now().millisecondsSinceEpoch;
  Completer<void> _next = Completer<void>();

  void note() {
    _count += 1;
    _next.complete();
    _next = Completer<void>();
  }

  /// The count, once it is no longer [seen] or [hold] has passed.
  Future<int> since(String? seen, Duration hold) async {
    if (seen == '$_count') {
      await _next.future.timeout(hold, onTimeout: () {});
    }
    return _count;
  }
}
