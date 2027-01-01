/// One train as `timings.jsonl` has it: the lines of its steps, then a line of
/// its own.
class const RecordedTrain({
  required final DateTime startedAt,
  required final Duration length,

  /// The starts of the ids of the items it carried; empty on a line written
  /// before they were recorded.
  required final List<String> itemIdStarts,

  /// The deploy jobs it queued; empty on a line written before they were
  /// recorded.
  required final List<String> deployJobIds,
  required final List<Map<String, dynamic>> steps,
}) {
  /// The trains that ran to their end, oldest first.
  static List<RecordedTrain> finishedIn(List<Map<String, dynamic>> records) {
    final List<RecordedTrain> trains = [];
    var steps = <Map<String, dynamic>>[];
    for (final record in records) {
      if (!_isOfTrain(record)) {
        steps.add(record);
        continue;
      }
      trains.add(
        RecordedTrain(
          startedAt: DateTime.parse(record['at'] as String),
          length: Duration(
            milliseconds: ((record['seconds'] as num) * 1000).round(),
          ),
          itemIdStarts: (record['items'] as List<dynamic>? ?? const [])
              .cast<String>(),
          deployJobIds: (record['deploys'] as List<dynamic>? ?? const [])
              .cast<String>(),
          // A killed train leaves steps and no line of its own.
          steps: _from(steps, record['at'] as String),
        ),
      );
      steps = [];
    }
    return trains;
  }

  /// The steps the train under way has finished, having started at [startedAt].
  static List<Map<String, dynamic>> stepsUnderWay(
    List<Map<String, dynamic>> records,
    String startedAt,
  ) =>
      _from(records.sublist(records.lastIndexWhere(_isOfTrain) + 1), startedAt);

  static bool _isOfTrain(Map<String, dynamic> record) =>
      (record['step'] as String).startsWith('train of ');

  static List<Map<String, dynamic>> _from(
    List<Map<String, dynamic>> steps,
    String startedAt,
  ) => [
    for (final step in steps)
      if ((step['at'] as String).compareTo(startedAt) >= 0) step,
  ];
}
