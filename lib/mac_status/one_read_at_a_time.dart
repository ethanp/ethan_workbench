/// Runs a read that is asked for from several sides. What changed while a read
/// was under way may have been missed by it, so a call then has it run once
/// more.
class OneReadAtATime(final Future<void> Function() _read) {
  Future<void>? _ongoing;
  bool _isAskedAgain = false;

  /// Ends once a read that began after this call has.
  Future<void> call() {
    if (_ongoing case final Future<void> ongoing) {
      _isAskedAgain = true;
      return ongoing;
    }
    return _ongoing = _readUntilNotAskedAgain().whenComplete(
      () => _ongoing = null,
    );
  }

  Future<void> _readUntilNotAskedAgain() async {
    do {
      _isAskedAgain = false;
      await _read();
    } while (_isAskedAgain);
  }
}
