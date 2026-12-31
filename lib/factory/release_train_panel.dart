import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'release_train_view.dart';

/// The release train's own widget on a wide Factory.
class const ReleaseTrainPanel({
  super.key,
  required final FactoryPipeline pipeline,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ECard(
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
          ReleaseTrainView(board: pipeline.trainBoard),
        ],
      ),
    );
  }
}
