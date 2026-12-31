import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'release_train.dart';

/// The release train in brief on a phone's Factory: a segment per check, the
/// one it is on, the time left and how many changes it holds.
class const ReleaseTrainCard({
  super.key,
  required final FactoryPipeline pipeline,
  required final VoidCallback onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TrainProgress? progress = pipeline.releaseTrain.progress;
    final TrainStep? current = progress?.currentStep;
    final int aboard = pipeline.titlesOn(.running).length;
    final int waiting = pipeline.titlesOn(.next).length;
    return ECard(
      padding: const EdgeInsets.all(ELayout.spaceMd),
      onActivated: onSelected,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text('Release train', style: FactoryText.sectionTitle),
              ),
              Text(pipeline.trainBoard.caption, style: FactoryText.trainTime),
            ],
          ),
          Text(
            [
              if (aboard > 0) '$aboard aboard',
              if (waiting > 0) '$waiting waiting',
            ].join(' · '),
            style: FactoryText.note,
          ),
          if (current != null) ...[
            ELayout.vSpace.sm,
            Row(
              spacing: 3,
              children: [
                for (final step in progress!.steps)
                  Expanded(child: _segment(step)),
              ],
            ),
            ELayout.vSpace.sm,
            Row(
              children: [
                Expanded(
                  child: Text(
                    progress.nameOf(current),
                    style: FactoryText.changeTitle,
                  ),
                ),
                Text(
                  '${current.overCount} of ${current.tests.length} ›',
                  style: FactoryText.note,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _segment(TrainStep step) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: LinearProgressIndicator(
      value: step.progress,
      minHeight: 8,
      color: step.state.color,
      backgroundColor: TrainTestState.waiting.color,
    ),
  );
}
