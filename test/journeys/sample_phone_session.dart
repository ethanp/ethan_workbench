import 'package:flutter/foundation.dart';
import 'package:workbench/deploy/deploy_trigger.dart';
import 'package:workbench/phone/last_known_status.dart';
import 'package:workbench/phone/phone_session.dart';
import 'package:workbench/phone/synced_workbench_data.dart';
import 'package:workbench/run/local_run_registry.dart';

import 'journey_worlds.dart';

/// A phone whose Mac is a sample world.
class SamplePhoneSession(final JourneyWorld _world) implements PhoneSession {
  @override
  LocalRunRegistry get localRunRegistry => _world.runRegistry;

  @override
  ValueListenable<LastKnownStatus?> get lastKnownStatus => ValueNotifier(null);

  @override
  SyncedWorkbenchData get syncedData => throw UnimplementedError();

  @override
  DeployTrigger get deployTrigger => _world.trigger(isPhone: true);

  @override
  void startListening() {}

  @override
  void pause() {}

  @override
  void resume() {}

  @override
  void close() {}
}
