/// Where a campaign update that waits stands among all that do.
class const UpdateTurn({
  /// From 1, which goes first.
  required final int place,

  /// How many updates wait, of every campaign, this one included.
  required final int waitingCount,

  /// What it waits for, as sentences to show as they are. The service alone
  /// words it, as the rule for starting updates is not the app's to know.
  required final String reason,
}) {
  factory fromJson(Map<String, dynamic> json) => UpdateTurn(
    place: json['place'] as int,
    waitingCount: json['waitingCount'] as int,
    reason: json['reason'] as String,
  );

  Map<String, Object> toJson() => {
    'place': place,
    'waitingCount': waitingCount,
    'reason': reason,
  };

  /// Such as `32nd of 34 updates`.
  String get caption => waitingCount == 1
      ? 'The only update waiting'
      : '$place$_ordinalEnding of $waitingCount updates';

  String get _ordinalEnding {
    if (place % 100 >= 11 && place % 100 <= 13) return 'th';
    return switch (place % 10) {
      1 => 'st',
      2 => 'nd',
      3 => 'rd',
      _ => 'th',
    };
  }
}
