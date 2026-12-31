import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'release_train.dart';

/// The running release train check by check: the changes aboard, a lane per
/// check, and the test files of the lane selected. With [isCompact] it is laid
/// out for the phone, where the names drop `_test` and only the five running
/// longest are listed.
class const ReleaseTrainView({
  super.key,
  required final FactoryPipeline pipeline,
  final bool isCompact = false,
}) extends StatefulWidget {
  @override
  State<ReleaseTrainView> createState() => _ReleaseTrainViewState();
}

class _ReleaseTrainViewState() extends State<ReleaseTrainView> {
  static const _nextUpListed = 4;
  static const _justPassedListed = 3;
  static const _compactRunningListed = 5;

  /// The lane tapped; until then the check with the most left is followed.
  String? _selectedStepId;
  String? _pickedFile;

  TrainProgress? get _progress => widget.pipeline.releaseTrain.progress;

  String _nameOf(TrainTest test) =>
      widget.isCompact ? test.shortName : test.name;

  @override
  Widget build(BuildContext context) {
    final TrainStep? step =
        _progress?.steps
            .where((step) => step.id == _selectedStepId)
            .firstOrNull ??
        _progress?.currentStep;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._changes(),
        if (step != null) ...[
          ELayout.vSpace.sm,
          for (final lane in _progress!.steps)
            _lane(lane, isSelected: lane.id == step.id),
          const Divider(height: ELayout.spaceLg),
          _stepHeading(step),
          ELayout.vSpace.sm,
          _squares(step),
          ELayout.vSpace.xs,
          Text(_pickedCaption(step), style: FactoryText.note),
          ELayout.vSpace.sm,
          _lists(step),
          ELayout.vSpace.sm,
          Text(
            'Ranges are the 10th to 90th percentile of past runs at a load '
            'like now’s.',
            style: FactoryText.note,
          ),
        ],
      ],
    );
  }

  List<Widget> _changes() {
    final List<String> aboard = widget.pipeline.titlesOn(.running);
    final List<String> waiting = widget.pipeline.titlesOn(.next);
    return [
      if (aboard.isNotEmpty)
        Text(
          aboard.join(widget.isCompact ? '\n' : ' · '),
          style: FactoryText.summary,
        ),
      if (waiting.isNotEmpty)
        Text('Next train: ${waiting.join(' · ')}', style: FactoryText.note),
    ];
  }

  Widget _lane(TrainStep lane, {required bool isSelected}) {
    return InkWell(
      borderRadius: BorderRadius.circular(ELayout.radiusSm),
      onTap: () => setState(() {
        _selectedStepId = lane.id;
        _pickedFile = null;
      }),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected ? EColors.accentSoft : null,
          borderRadius: BorderRadius.circular(ELayout.radiusSm),
        ),
        child: Row(
          children: [
            SizedBox(
              width: widget.isCompact ? 112 : 160,
              child: Text(_progress!.nameOf(lane), style: FactoryText.note),
            ),
            ELayout.hSpace.sm,
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: lane.progress,
                  minHeight: 8,
                  color: lane.state.color,
                  backgroundColor: TrainTestState.waiting.color,
                ),
              ),
            ),
            SizedBox(
              width: 56,
              child: Text(
                '${lane.overCount}/${lane.tests.length}',
                textAlign: TextAlign.right,
                style: FactoryText.note,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepHeading(TrainStep step) {
    final int failed = step.testsIn(.failed).length;
    final int rerunning = step.testsIn(.rerunning).length;
    final int flaky = step.testsIn(.flaky).length;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: ELayout.spaceMd,
      children: [
        Text(
          [
            _progress!.nameOf(step),
            if (!step.state.isOver && step.left != null && step.left!.high >= 1)
              '${step.left!.caption} left',
          ].join(' · '),
          style: FactoryText.control,
        ),
        Text(
          [
            '${step.testsIn(.passed).length} passed',
            '${step.testsIn(.running).length} running',
            '${step.testsIn(.waiting).length} to go',
            if (rerunning > 0) '$rerunning rerunning',
            if (flaky > 0) '$flaky flaky',
            if (failed > 0) '$failed failed',
          ].join(' · '),
          style: FactoryText.note,
        ),
      ],
    );
  }

  Widget _squares(TrainStep step) {
    return Wrap(
      spacing: 3,
      runSpacing: 3,
      children: [
        for (final test in step.tests)
          Semantics(
            label: '${_nameOf(test)}: ${test.state.caption}',
            button: true,
            child: GestureDetector(
              key: ValueKey('square ${test.file}'),
              onTap: () => setState(() => _pickedFile = test.file),
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: test.state.color,
                  borderRadius: BorderRadius.circular(3),
                  border: test.file == _pickedFile
                      ? Border.all(color: EColors.textPrimary, width: 2)
                      : null,
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _pickedCaption(TrainStep step) {
    final TrainTest? picked = step.tests
        .where((test) => test.file == _pickedFile)
        .firstOrNull;
    if (picked == null) return 'Tap a square for its file';
    final String time = switch (picked.state) {
      .waiting => 'expected ${picked.expectedCaption}',
      .running => 'for ${_elapsedCaption(picked)}',
      .passed || .failed when picked.seconds != null =>
        'in ${SecondsRange.secondsCaption(picked.seconds!)}',
      _ => '',
    };
    return '${_nameOf(picked)}: ${picked.state.caption} $time'.trimRight();
  }

  String _elapsedCaption(TrainTest test) => SecondsRange.secondsCaption(
    test.runningFor(widget.pipeline.readAt).inSeconds.toDouble(),
  );

  Widget _lists(TrainStep step) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in [_underWay(step), _nextUp(step), _justPassed(step)])
          if (group.isNotEmpty) ...[...group, ELayout.vSpace.sm],
      ],
    );
  }

  /// Failed files, then those being rerun alone, then running ones, longest
  /// running first, then the flaky.
  List<Widget> _underWay(TrainStep step) {
    final List<TrainTest> failed = step.testsIn(.failed);
    final List<TrainTest> rerunning = step.testsIn(.rerunning);
    final List<TrainTest> flaky = step.testsIn(.flaky);
    final List<TrainTest> running = step.testsIn(.running)
      ..sort(
        (left, right) => right
            .runningFor(widget.pipeline.readAt)
            .compareTo(left.runningFor(widget.pipeline.readAt)),
      );
    final int listed = widget.isCompact
        ? _compactRunningListed
        : running.length;
    return [
      if (failed.isNotEmpty) ...[
        _listHeading('Failed'),
        for (final test in failed)
          _testRow(
            test,
            // A check still running has not rerun its failures yet.
            step.state == .running ? 'will rerun alone' : 'failed',
          ),
      ],
      if (rerunning.isNotEmpty) ...[
        _listHeading('Failed in the run'),
        for (final test in rerunning) _testRow(test, 'rerunning alone'),
      ],
      if (running.isNotEmpty) ...[
        _listHeading('Running now'),
        for (final test in running.take(listed))
          _testRow(test, _elapsedCaption(test)),
        if (running.length > listed)
          Text(
            'and ${running.length - listed} more running',
            style: FactoryText.note,
          ),
      ],
      if (flaky.isNotEmpty) ...[
        _listHeading('Flaky'),
        for (final test in flaky) _testRow(test, 'passed alone'),
      ],
    ];
  }

  List<Widget> _nextUp(TrainStep step) {
    final List<TrainTest> waiting = step.testsIn(.waiting);
    return [
      if (waiting.isNotEmpty) ...[
        // Flutter and node pick the order, so this is a guess.
        _listHeading('Next up, order may differ'),
        for (final test in waiting.take(_nextUpListed))
          _testRow(test, test.expectedCaption),
        if (waiting.length > _nextUpListed)
          Text(
            'and ${waiting.length - _nextUpListed} more',
            style: FactoryText.note,
          ),
      ],
    ];
  }

  List<Widget> _justPassed(TrainStep step) {
    DateTime endOf(TrainTest test) => (test.startedAt ?? DateTime(0)).add(
      Duration(milliseconds: ((test.seconds ?? 0) * 1000).round()),
    );
    final List<TrainTest> passed = step.testsIn(.passed)
      ..sort((left, right) => endOf(right).compareTo(endOf(left)));
    return [
      if (passed.isNotEmpty) ...[
        _listHeading('Just passed'),
        for (final test in passed.take(_justPassedListed))
          _testRow(
            test,
            test.seconds == null
                ? ''
                : SecondsRange.secondsCaption(test.seconds!),
          ),
      ],
    ];
  }

  Widget _listHeading(String heading) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Text(heading, style: FactoryText.note),
  );

  Widget _testRow(TrainTest test, String figure) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: test.state.color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          ELayout.hSpace.sm,
          Expanded(child: Text(_nameOf(test), style: FactoryText.changeTitle)),
          ELayout.hSpace.sm,
          Text(figure, style: FactoryText.note),
        ],
      ),
    );
  }
}
