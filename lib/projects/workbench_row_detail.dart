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

/// The [WorkbenchRowDetail]s a row shows: every detail from the first one
/// not yet given up onward.
class const WorkbenchRowDetails._(final int _droppedCount) {
  static const all = WorkbenchRowDetails._(0);

  /// Every level of detail, from [all] to none, in the order a narrowing
  /// list walks them.
  static List<WorkbenchRowDetails> get narrowing => [
    for (
      var dropped = 0;
      dropped <= WorkbenchRowDetail.values.length;
      dropped++
    )
      WorkbenchRowDetails._(dropped),
  ];

  bool shows(WorkbenchRowDetail detail) => detail.index >= _droppedCount;

  @override
  bool operator ==(Object other) =>
      other is WorkbenchRowDetails && other._droppedCount == _droppedCount;

  @override
  int get hashCode => _droppedCount.hashCode;

  @override
  String toString() => 'WorkbenchRowDetails(dropped $_droppedCount)';
}
