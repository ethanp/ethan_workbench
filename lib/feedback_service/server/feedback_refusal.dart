/// A request the service turns down, with the HTTP status that says why.
class const FeedbackRefusal(final int status, final String message)
    implements Exception {
  @override
  String toString() => message;
}
