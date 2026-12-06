import 'package:material_ui/material_ui.dart';

/// A piece of the project list's detail, in the order it is dropped as the
/// window narrows: the first constant goes first. Reorder the constants to
/// change what the list gives up before what.
///
/// Every row drops the same details at the same width, so columns still
/// line up down the list ([WorkbenchRowDetails]).
enum WorkbenchRowDetail() {
  /// `Line age`, `Commit`, `Diff` beside SOURCE's values. The icons and the
  /// column header already name them.
  sourceTitles,

  /// `Simulator`, `iPhone`, `Mac` beside RUN's icons, which already name the
  /// device.
  runDeviceNames,

  /// DEPLOY's `Changed`, `Queued`, `Running`: the line's tint and left edge
  /// still carry the status.
  statusWords,

  /// `20h ago`, `No target` beside DEPLOY's icons.
  deployAges,

  /// Room around the app icon and name past the narrowest identity that
  /// still names the app (a long name scales down to fit).
  identitySpareRoom,

  /// The SOURCE column itself.
  sourceColumn,
}

/// The [WorkbenchRowDetail]s a row shows at its width: every detail from
/// the first one not yet dropped onward.
class const WorkbenchRowDetails._(final int _droppedCount) {
  static const all = WorkbenchRowDetails._(0);

  /// Every level of detail, from [all] to none, in the order a narrowing
  /// row walks them.
  static List<WorkbenchRowDetails> get narrowing => [
    for (
      var dropped = 0;
      dropped <= WorkbenchRowDetail.values.length;
      dropped++
    )
      WorkbenchRowDetails._(dropped),
  ];

  bool shows(WorkbenchRowDetail detail) => detail.index >= _droppedCount;

  /// The details of the row around [context]; [all] outside a row.
  static WorkbenchRowDetails of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<WorkbenchRowDetailsScope>()
          ?.details ??
      all;

  @override
  bool operator ==(Object other) =>
      other is WorkbenchRowDetails && other._droppedCount == _droppedCount;

  @override
  int get hashCode => _droppedCount.hashCode;

  @override
  String toString() => 'WorkbenchRowDetails(dropped $_droppedCount)';
}

/// Hands a row's [WorkbenchRowDetails] to the columns inside it.
class const WorkbenchRowDetailsScope({
  required final WorkbenchRowDetails details,
  required super.child,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(WorkbenchRowDetailsScope oldWidget) =>
      oldWidget.details != details;
}
