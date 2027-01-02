import 'stored_json.dart';

/// What the session on an item asks the user, kept on that session's record. It
/// waits for as long as the session has the item, whether or not its hook or its
/// process still runs, and closes with that record: whoever takes the item next
/// starts from what the conversation says.
///
///     { id, filedUnder, askedAt, context?, questions,
///       pictures: [{ label, prompt, option?, file }],
///       answers?, answeredAt?, settled?: inSession | byHook, settledAt? }
///
/// `filedUnder` is the id it has under /questions. `settled` says that nobody
/// has to bring the answer any more: it was dealt with in the session, or the
/// session's hook took it there. An answer the session starter brings ends the
/// record instead, as `asked`, at that time.
extension type const SessionQuestion(Map<String, dynamic> json)
    implements Object {
  /// A hook asks every 5 seconds. One that has not taken the answer by now is
  /// gone, and the session starter brings it.
  static const _hookTakesWithin = Duration(seconds: 30);

  String get id => json.text('id')!;
  String get filedUnder => json.text('filedUnder')!;
  String get askedAt => json.text('askedAt')!;
  String? get answeredAt => json.text('answeredAt');
  Map<String, dynamic>? get answers => json.object('answers');
  List<Map<String, dynamic>> get pictures => json.objects('pictures');

  bool get isSettled => json['settled'] != null;
  bool get wasTakenByHook => json['settled'] == 'byHook';
  bool get isOpen => !isSettled && answeredAt == null;

  /// Whether it is answered and no hook has come for the answer.
  bool isAnswerDue(DateTime now) =>
      !isSettled &&
      answeredAt != null &&
      now.difference(DateTime.parse(answeredAt!)) > _hookTakesWithin;
}
