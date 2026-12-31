import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'release_train_view.dart';

/// The release train on a phone, opened from its card on Factory.
class const ReleaseTrainScreen({
  super.key,
  required final ValueListenable<FactoryPipeline?> pipelineReadings,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<FactoryPipeline?>(
      valueListenable: pipelineReadings,
      builder: (context, pipeline, _) => EScaffoldShell(
        appBar: EAppHeader(
          eyebrow: AppIdentity.displayName,
          title: 'Release train',
        ),
        body: EPageScrollView(
          child: !pipeline!.releaseTrain.isUnderWay
              ? Text(
                  'No train is running and no change waits for one.',
                  style: FactoryText.lineSummary,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(pipeline.trainCaption, style: FactoryText.trainTime),
                    ELayout.vSpace.xs,
                    ReleaseTrainView(pipeline: pipeline, isCompact: true),
                  ],
                ),
        ),
      ),
    );
  }
}
