import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../checks/test_temp_files.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';

/// What test runs hold on the disk: the temp folder of each run going on, and
/// what runs that died left behind before it was removed.
class const TestTempFilesCards({
  super.key,
  required final TestTempFiles files,

  /// Names the sessions that the runs are of.
  required final List<DashboardSession> sessions,
}) extends StatefulWidget {
  @override
  State<TestTempFilesCards> createState() => _TestTempFilesCardsState();
}

class _TestTempFilesCardsState() extends State<TestTempFilesCards> {
  /// Narrower than this, the cards stack and a run's figures go under its name.
  static const _narrowestSideBySide = 700.0;

  /// Dead runs shown before a press.
  static const _shownUnpressed = 5;

  bool _showsAllDeadRuns = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _narrowestSideBySide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ELayout.spaceSm,
            children: [
              _ongoingCard(isCompact: true),
              _deadCard(isCompact: true),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: ELayout.spaceSm,
          children: [
            Expanded(flex: 3, child: _ongoingCard(isCompact: false)),
            Expanded(flex: 2, child: _deadCard(isCompact: false)),
          ],
        );
      },
    );
  }

  Widget _ongoingCard({required bool isCompact}) {
    final TestTempFiles files = widget.files;
    final bool isAllInUse = files.notYetRemovedBytes == 0;
    return _card(
      title: 'Test temp files',
      aside: files.totalBytes == 0
          ? 'none'
          : '${_size(files.totalBytes)}${isAllInUse ? ', all in use' : ''}',
      rows: [
        if (files.ongoing.isEmpty)
          Text('No test run is going on', style: DashboardText.note),
        for (final folder in files.ongoing)
          _ongoingRow(folder, isCompact: isCompact),
        isAllInUse
            ? _verdict('No ended run has files left', EColors.success)
            : _verdict(
                '${_size(files.notYetRemovedBytes)} left by runs that died '
                'goes when the next run begins',
                EColors.warning,
              ),
      ],
    );
  }

  Widget _ongoingRow(OngoingTestTempFolder folder, {required bool isCompact}) {
    final String running =
        'running ${clock.now().difference(folder.startedAt).formattedMinutesOrSeconds}';
    final Widget name = Text(_nameOf(folder), style: DashboardText.name);
    const dot = Padding(
      padding: EdgeInsets.only(top: 4, right: 10),
      child: SizedBox.square(
        dimension: 8,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: EColors.success,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
    if (isCompact) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          dot,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                name,
                Text(running, style: DashboardText.note),
              ],
            ),
          ),
          ELayout.hSpace.sm,
          Text(_size(folder.bytes), style: DashboardText.detail),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ELayout.spaceSm,
      children: [
        Expanded(
          flex: 5,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              dot,
              Expanded(child: name),
            ],
          ),
        ),
        Expanded(flex: 3, child: Text(running, style: DashboardText.note)),
        Expanded(
          flex: 2,
          child: Text(_size(folder.bytes), style: DashboardText.detail),
        ),
        Expanded(
          flex: 3,
          child: Text('goes when it ends', style: DashboardText.note),
        ),
      ],
    );
  }

  /// The project, and the session or the release train that tests it.
  String _nameOf(OngoingTestTempFolder folder) {
    if (folder.isForTrain) return '${folder.project} · release train';
    for (final session in widget.sessions) {
      if (folder.feedbackIds.any(
        (start) => session.feedbackId?.startsWith(start) ?? false,
      )) {
        return '${folder.project} · ${session.name}';
      }
    }
    return folder.project;
  }

  Widget _deadCard({required bool isCompact}) {
    final List<DeadTestRun> deadRuns = widget.files.deadRuns;
    final int unshownCount = _showsAllDeadRuns
        ? 0
        : deadRuns.length - _shownUnpressed;
    return _card(
      title: 'Left by runs that died',
      aside: 'past 7 days',
      rows: [
        for (final run
            in _showsAllDeadRuns ? deadRuns : deadRuns.take(_shownUnpressed))
          _deadRow(run, isCompact: isCompact),
        if (unshownCount > 0)
          InkWell(
            onTap: () => setState(() => _showsAllDeadRuns = true),
            child: Text(
              '$unshownCount more, '
              '${_size(deadRuns.skip(_shownUnpressed).fold(0, (total, run) => total + run.bytes))}',
              style: DashboardText.note.copyWith(color: EColors.accentGlow),
            ),
          ),
        deadRuns.isEmpty
            ? Text('None', style: DashboardText.note)
            : _verdict('All of it has been removed', EColors.success),
      ],
    );
  }

  Widget _deadRow(DeadTestRun run, {required bool isCompact}) {
    final Widget began = Text(
      DateFormat('EEE h:mm a').format(run.startedAt),
      style: DashboardText.note,
    );
    final Widget what = Text(
      '${run.project}, ${run.death.label}',
      style: DashboardText.detail,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ELayout.spaceSm,
      children: [
        if (isCompact)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [what, began],
            ),
          )
        else ...[
          SizedBox(width: 84, child: began),
          Expanded(child: what),
        ],
        Text(_size(run.bytes), style: DashboardText.detail),
      ],
    );
  }

  Widget _verdict(String text, Color color) =>
      Text(text, style: DashboardText.note.copyWith(color: color));

  Widget _card({
    required String title,
    required String aside,
    required List<Widget> rows,
  }) {
    return ECard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(child: Text(title, style: DashboardText.sectionTitle)),
                Text(aside, style: DashboardText.note),
              ],
            ),
          ),
          for (final row in rows)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: EColors.border, width: 0.6),
                ),
              ),
              child: row,
            ),
        ],
      ),
    );
  }

  /// In binary units, as the disk's tile counts.
  String _size(int bytes) {
    final double megabytes = bytes / (1 << 20);
    if (megabytes < 1000) return '${megabytes.round()} MB';
    return '${(megabytes / 1024).toStringAsFixed(1)} GB';
  }
}
