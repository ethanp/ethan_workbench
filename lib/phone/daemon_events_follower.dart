import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';

const _log = ELogger('DaemonEvents');

/// Keeps one of the daemon's event streams open for as long as it is wanted.
/// When the stream ends or fails it is opened again, sooner at first and then
/// every [_longestWait]. Never more than one is open or waited for.
class DaemonEventsFollower<T>({
  /// As the log names it.
  required final String name,
  required final Stream<T> Function() _open,
  required final void Function(T event) _onEvent,
}) {
  static const _firstWait = Duration(seconds: 1);
  static const _longestWait = Duration(seconds: 10);

  /// A stream open for this long had not failed to open, even if quiet.
  static const _steadyAfter = Duration(seconds: 30);

  bool _isWanted = false;
  StreamSubscription<T>? _events;
  Timer? _reopening;
  int _failuresInARow = 0;

  /// Warned of once: the same one repeats for as long as the Mac is away.
  String? _lastFailure;

  void start() {
    if (_isWanted) return;
    _isWanted = true;
    _follow();
  }

  void stop() {
    _isWanted = false;
    _letGo();
  }

  /// Opens it anew at once, for when the connection is probably dead without
  /// having said so. Does nothing unless started.
  void reopen() {
    if (!_isWanted) return;
    _letGo();
    _failuresInARow = 0;
    _follow();
  }

  void _letGo() {
    _reopening?.cancel();
    _reopening = null;
    unawaited(_events?.cancel());
    _events = null;
  }

  void _follow() {
    final DateTime openedAt = clock.now();
    _events = _open().listen(
      (event) {
        _failuresInARow = 0;
        _lastFailure = null;
        _onEvent(event);
      },
      onError: (Object error) => _warnOnce('$error'),
      onDone: () {
        _events = null;
        if (clock.now().difference(openedAt) >= _steadyAfter) {
          _failuresInARow = 0;
        }
        final Duration wait = _firstWait * pow(2, min(_failuresInARow++, 4));
        _reopening = Timer(wait < _longestWait ? wait : _longestWait, _follow);
      },
    );
  }

  void _warnOnce(String failure) {
    if (failure == _lastFailure) return;
    _lastFailure = failure;
    _log.warn('$name: $failure');
  }
}
