import 'stored_json.dart';

/// What the session on an item asks the user, kept on that session's record. It
/// waits for as long as the session has the item, whether or not its hook or its
/// process still runs, and closes with that record: whoever takes the item next
/// starts from what the conversation says.
///
///     { id, filedUnder, askedAt, context?, questions,
///       pictures: [{ label, prompt, option?, file }],
///       answers?, answeredAt?, bayGivenAt?, settled?: inSession | byHook,
///       settledAt? }
///
/// `filedUnder` is the id it has under /questions. An answer given in Workbench
/// is kept until the session starter gives the session a bay, at `bayGivenAt`, and
/// only then reaches it. `settled` says that nobody
/// has to bring the answer any more: it was dealt with in the session, or the
/// session's hook took it there. An answer the session starter brings ends the
/// record instead, as `asked`, at that time.
extension type const SessionQuestion(Map<String, dynamic> json)
    implements Object {
  /// A hook asks every 5 seconds. One that has not taken the answer so long after
  /// its session got a bay is gone, and the session starter brings it.
  static const hookTakesWithin = Duration(seconds: 30);

  String get id => json.text('id')!;
  String get filedUnder => json.text('filedUnder')!;
  String get askedAt => json.text('askedAt')!;
  String? get answeredAt => json.text('answeredAt');
  String? get bayGivenAt => json.text('bayGivenAt');
  String? get settledAt => json.text('settledAt');
  Map<String, dynamic>? get answers => json.object('answers');
  List<Map<String, dynamic>> get pictures => json.objects('pictures');

  bool get isSettled => json['settled'] != null;
  bool get wasTakenByHook => json['settled'] == 'byHook';
  bool get isOpen => !isSettled && answeredAt == null;

  /// Whether it is answered and its session has no bay to go on in.
  bool get isHeldForBay =>
      !isSettled && answeredAt != null && bayGivenAt == null;

  /// Whether the session starter is to see that its session gets the answer:
  /// it is held for a bay, or no hook has come for it since there was one.
  bool isAnswerDue(DateTime now) =>
      isHeldForBay ||
      (!isSettled &&
          bayGivenAt != null &&
          now.difference(DateTime.parse(bayGivenAt!)) > hookTakesWithin);
}
