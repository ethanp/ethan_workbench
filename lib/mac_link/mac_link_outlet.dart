import 'dart:async';
import 'dart:math';

import 'mac_link_frame.dart';

/// Sends one stream's body over the Mac link, never more than [window] bytes
/// ahead of what the other end has passed on. So a slow reader holds up its own
/// stream alone, and neither end keeps more than a window of it.
class MacLinkOutlet({
  required final int streamId,
  required final void Function(MacLinkFrame frame) send,
}) {
  static const window = 256 * 1024;

  /// Small enough that streams with something to send take turns.
  static const _chunkBytes = 16 * 1024;

  int _credit = window;
  Completer<void>? _creditArrival;
  bool _isClosed = false;

  void grant(int bytes) {
    _credit += bytes;
    _wake();
  }

  /// What is still unsent is dropped, and [sendAll] completes.
  void close() {
    _isClosed = true;
    _wake();
  }

  void _wake() {
    _creditArrival?.complete();
    _creditArrival = null;
  }

  /// Completes once all of [bytes] is sent, or the outlet closed. One call at a
  /// time: a second would mix its bytes with the first's.
  Future<void> sendAll(List<int> bytes) async {
    var sent = 0;
    while (sent < bytes.length) {
      while (_credit <= 0 && !_isClosed) {
        await (_creditArrival ??= Completer<void>()).future;
      }
      if (_isClosed) return;
      final int length = min(min(_chunkBytes, _credit), bytes.length - sent);
      _credit -= length;
      send(
        MacLinkFrame(
          MacLinkFrameKind.chunk,
          streamId: streamId,
          payload: bytes.sublist(sent, sent + length),
        ),
      );
      sent += length;
    }
  }
}
