import 'dart:async';
import 'dart:io';

import 'mac_link_frame.dart';

/// How soon a silent end counts as gone. A Mac that falls asleep leaves its
/// connection open, so only silence tells.
class const MacLinkPulse({
  final Duration beatEvery = const Duration(seconds: 2),

  /// Checked at each beat, so it can take one beat longer.
  final Duration goneAfter = const Duration(seconds: 8),
});

/// One connection of the Mac link, at either end. It closes itself once the
/// other end has gone silent.
class MacLinkSocket({
  required final WebSocket webSocket,
  required final void Function(MacLinkFrame frame) onFrame,

  /// Called once, however it closes, [close] included.
  required final void Function() onClosed,
  required final void Function(String line) log,
  final MacLinkPulse pulse = const MacLinkPulse(),
}) {
  this {
    webSocket.listen(
      (message) {
        if (_isClosed) return;
        // By the clock on the wall, which goes on while this Mac sleeps.
        _lastHeardAt = DateTime.now();
        final MacLinkFrame? frame = MacLinkFrame.decode(message);
        if (frame == null) return;
        try {
          onFrame(frame);
        } on Object catch (error) {
          // Escaping this listener, it would end the whole program.
          log('The Mac link sent what cannot be read: $error');
          unawaited(close());
        }
      },
      onError: (Object _) => unawaited(close()),
      onDone: () => unawaited(close()),
      cancelOnError: true,
    );
    _beat = Timer.periodic(pulse.beatEvery, (_) {
      if (DateTime.now().difference(_lastHeardAt) >= pulse.goneAfter) {
        unawaited(close());
        return;
      }
      send(const MacLinkFrame(MacLinkFrameKind.stillHere));
    });
  }

  static const _closingTakesAtMost = Duration(seconds: 1);

  late final Timer _beat;
  DateTime _lastHeardAt = DateTime.now();
  bool _isClosed = false;

  DateTime get lastHeardAt => _lastHeardAt;

  void send(MacLinkFrame frame) {
    if (!_isClosed) webSocket.add(frame.encode());
  }

  /// Completes once what was sent has gone out, or soon after if it cannot.
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _beat.cancel();
    onClosed();
    try {
      await webSocket.close().timeout(_closingTakesAtMost);
    } on Exception {
      // The other end is gone; there is nobody left to close with.
    }
  }
}
