import 'package:flutter/foundation.dart';

/// A piece of a project row's labeling, in the order it is given up once
/// even the tallest row composition is too wide: the first constant goes
/// first. Every row gives up the same details, so the columns still line up
/// down the list ([WorkbenchRowDetails]).
enum WorkbenchRowDetail() {
  /// `Mac`, `iPhone` beside DEPLOY's icons. RUN names the same devices.
  deployTargetNames,

  /// `Commit`, `Diff`, `Line age` beside SOURCE's values; their icons and
  /// the column header still name them.
  sourceTitles,

  /// DEPLOY's `Changed`, `Current`, `Queued`, `Running`. The cell's tint
  /// still carries every status that needs a look.
  deployStatusWords,

  /// `iPhone` and `Simulator` in RUN; without it they are `Phone` and `Sim`.
  fullRunDeviceNames,

  /// DEPLOY's last install or remaining time. The tooltip keeps the age.
  deployAges,

  /// Keep a short RUN target label as long as the column can fit it.
  runDeviceNames,
}

/// The [WorkbenchRowDetail]s a row shows.
class const WorkbenchRowDetails._(final Set<WorkbenchRowDetail> _shown) {
  static final all = WorkbenchRowDetails._(WorkbenchRowDetail.values.toSet());

  /// Cells in a column headed by their own target: only what the header
  /// does not already say.
  static const underTargetHeaders = WorkbenchRowDetails._({
    WorkbenchRowDetail.deployAges,
  });

  /// Every level of detail a narrowing table walks, from [all] to none.
  static List<WorkbenchRowDetails> get narrowing => [
    for (
      var dropped = 0;
      dropped <= WorkbenchRowDetail.values.length;
      dropped++
    )
      WorkbenchRowDetails._(WorkbenchRowDetail.values.skip(dropped).toSet()),
  ];

  bool shows(WorkbenchRowDetail detail) => _shown.contains(detail);

  @override
  bool operator ==(Object other) =>
      other is WorkbenchRowDetails && setEquals(other._shown, _shown);

  @override
  int get hashCode => Object.hashAllUnordered(_shown);

  @override
  String toString() => 'WorkbenchRowDetails(${_shown.map((d) => d.name)})';
}
