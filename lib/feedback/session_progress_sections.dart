import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'session_progress.dart';

/// The session's own plan, its done steps ticked with how long each took.
class const SessionPlanSection({
  super.key,
  required final FeedbackProgress progress,
  required final bool isStopped,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final PlanStep? currentStep = progress.currentPlanStep;
    final int doneCount = progress.plan
        .where((planStep) => planStep.doneAt != null)
        .length;
    DateTime? stepBegan = progress.spans.firstOrNull?.startedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          "CLAUDE'S PLAN  ·  $doneCount OF ${progress.plan.length} DONE",
          style: InboxText.sectionLabel,
        ),
        for (final planStep in progress.plan)
          if (planStep.doneAt case final DateTime doneAt)
            _CheckRow(
              mark: _CheckMark.done,
              label: planStep.title,
              trailing: stepBegan == null
                  ? null
                  : _minutesBetween(stepBegan, stepBegan = doneAt),
            )
          else if (planStep == currentStep)
            _CheckRow(
              mark: _CheckMark.current,
              label: planStep.title,
              trailing: isStopped ? 'stopped' : 'now',
            )
          else
            _CheckRow(mark: _CheckMark.pending, label: planStep.title),
      ],
    );
  }

  String _minutesBetween(DateTime start, DateTime end) {
    final int minutes = end.difference(start).inMinutes;
    return minutes < 1 ? '<1 min' : '$minutes min';
  }
}

/// What the session's changes and commands show to be true, and what is still
/// to happen before they reach the user.
class const SessionProofSection({
  super.key,
  required final FeedbackProgress progress,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ProvenTestRun? testRun = progress.testRun;
    final int fileCount = progress.changedFileCount;
    final String stillMissing = [
      if (progress.landedAt == null) 'main',
      if (progress.needsServerDeploy && progress.serverDeployedAt == null)
        'server',
      if (progress.needsPhoneInstall && progress.phoneInstalledAt == null)
        'your iPhone',
    ].join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('PROVEN SO FAR', style: InboxText.sectionLabel),
        if (fileCount > 0)
          _proven(
            fileCount == 1 ? '1 file changed' : '$fileCount files changed',
            progress.filesChangedAt,
          )
        else
          const _CheckRow(
            mark: _CheckMark.pending,
            label: 'Nothing changed yet',
          ),
        if (testRun != null) _testRunRow(testRun),
        if (progress.landedAt case final DateTime landedAt)
          _proven('On main', landedAt),
        if (progress.serverDeployedAt case final DateTime deployedAt)
          _proven('Server deployed', deployedAt),
        if (progress.macInstalledAt case final DateTime installedAt)
          _proven('Installed on the Mac', installedAt),
        if (progress.phoneInstalledAt case final DateTime installedAt)
          _proven('Installed on your iPhone', installedAt),
        if (fileCount > 0 && stillMissing.isNotEmpty)
          _CheckRow(mark: _CheckMark.pending, label: 'Not yet: $stillMissing'),
      ],
    );
  }

  Widget _proven(String label, DateTime? at) =>
      _CheckRow(mark: _CheckMark.done, label: label, trailing: at?.clockTime());

  Widget _testRunRow(ProvenTestRun testRun) {
    return _CheckRow(
      mark: !testRun.passed
          ? _CheckMark.failed
          : testRun.isSinceLastChange
          ? _CheckMark.done
          : _CheckMark.pending,
      label: !testRun.passed
          ? 'Tests failed'
          : testRun.isSinceLastChange
          ? testRun.count == null
                ? 'Tests passed'
                : '${testRun.count} tests passed'
          : 'Tests passed before the last change',
      trailing: testRun.at.clockTime(),
    );
  }
}

/// How the session's time went, and what it said, newest first.
class const SessionDiarySection({
  super.key,
  required final FeedbackProgress progress,

  /// Where the time ribbon ends: now, or when the session stopped.
  required final DateTime until,
}) extends StatefulWidget {
  @override
  State<SessionDiarySection> createState() => _SessionDiarySectionState();
}

class _SessionDiarySectionState() extends State<SessionDiarySection> {
  static const _sentencesBeforeExpanding = 3;

  bool _showsEarlier = false;

  @override
  Widget build(BuildContext context) {
    final List<SessionSentence> newestFirst = widget.progress.diary.reversed
        .toList();
    final int earlierCount = newestFirst.length - _sentencesBeforeExpanding;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('DIARY', style: InboxText.sectionLabel),
        if (widget.progress.spans.isNotEmpty) ..._timeRibbon(),
        for (final (index, sentence)
            in newestFirst.take(_showsEarlier ? newestFirst.length : 3).indexed)
          _sentenceRow(sentence, isLatest: index == 0),
        if (earlierCount > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _showsEarlier = !_showsEarlier),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.only(top: ELayout.spaceSm),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: InboxText.meta,
              ),
              child: Text(
                _showsEarlier ? 'Show less' : '$earlierCount earlier',
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _timeRibbon() {
    final List<ActivitySpan> spans = widget.progress.spans;
    final List<({SessionActivity activity, Duration length})> stretches = [
      for (final (index, span) in spans.indexed)
        (
          activity: span.activity,
          length:
              (index + 1 < spans.length
                      ? spans[index + 1].startedAt
                      : widget.until)
                  .difference(span.startedAt),
        ),
    ];
    return [
      ELayout.vSpace.sm,
      SizedBox(
        height: ELayout.typeSize(30),
        child: ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(5)),
          child: CustomPaint(painter: _TimeRibbonPainter(stretches)),
        ),
      ),
      ELayout.vSpace.xs,
      Wrap(
        spacing: ELayout.spaceMd,
        children: [
          for (final activity in SessionActivity.values)
            if (stretches.any((stretch) => stretch.activity == activity))
              _legendEntry(
                activity,
                stretches
                    .where((stretch) => stretch.activity == activity)
                    .fold(
                      Duration.zero,
                      (sum, stretch) => sum + stretch.length,
                    ),
              ),
        ],
      ),
    ];
  }

  Widget _legendEntry(SessionActivity activity, Duration total) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 8, height: 8, color: activity.color),
      ELayout.hSpace.xs,
      Text(
        '${activity.nameAsCapitalizedWords} '
        '${total.inMinutes < 1 ? '${total.inSeconds}s' : '${total.inMinutes}m'}',
        style: InboxText.meta,
      ),
    ],
  );

  Widget _sentenceRow(SessionSentence sentence, {required bool isLatest}) =>
      Padding(
        padding: const EdgeInsets.only(top: ELayout.spaceSm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: ELayout.typeSize(62),
              child: Text(sentence.at.clockTime(), style: InboxText.meta),
            ),
            Expanded(
              child: SelectableText(
                sentence.text,
                style: isLatest ? InboxText.detail : InboxText.meta,
              ),
            ),
          ],
        ),
      );
}

class const _TimeRibbonPainter(
  final List<({SessionActivity activity, Duration length})> stretches,
) extends CustomPainter {
  static const _gap = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final int totalMs = stretches.fold(
      0,
      (sum, stretch) => sum + stretch.length.inMilliseconds,
    );
    if (totalMs <= 0) return;
    double left = 0;
    for (final stretch in stretches) {
      final double width = size.width * stretch.length.inMilliseconds / totalMs;
      // A sliver narrower than the gap still shows, as itself.
      canvas.drawRect(
        Rect.fromLTWH(left, 0, max(width - _gap, min(width, 1)), size.height),
        Paint()..color = stretch.activity.color,
      );
      left += width;
    }
  }

  @override
  bool shouldRepaint(_TimeRibbonPainter oldDelegate) => true;
}

extension on SessionActivity {
  Color get color => switch (this) {
    SessionActivity.reading => EColors.pending,
    SessionActivity.changing => EColors.accentGlow,
    SessionActivity.running => EColors.warning,
    SessionActivity.shipping => EColors.success,
  };
}

enum _CheckMark({required final IconData icon, required final Color color}) {
  done(icon: Icons.check_circle, color: EColors.success),
  current(icon: Icons.radio_button_checked, color: EColors.accentGlow),
  pending(icon: Icons.radio_button_unchecked, color: EColors.textMuted),
  failed(icon: Icons.cancel, color: EColors.danger),
}

/// One line of the plan or of what is proven.
class const _CheckRow({
  required final _CheckMark mark,
  required final String label,
  final String? trailing,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: ELayout.spaceSm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(mark.icon, size: ELayout.typeSize(16), color: mark.color),
        ELayout.hSpace.sm,
        Expanded(
          child: Text(
            label,
            style: mark == _CheckMark.pending
                ? InboxText.meta
                : InboxText.rowTitle,
          ),
        ),
        if (trailing != null) ...[
          ELayout.hSpace.sm,
          Text(trailing!, style: InboxText.meta),
        ],
      ],
    ),
  );
}
