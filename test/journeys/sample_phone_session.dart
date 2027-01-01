import 'package:flutter/foundation.dart';
import 'package:workbench/deploy/deploy_trigger.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/phone_session.dart';
import 'package:workbench/run/local_run_registry.dart';

import 'journey_worlds.dart';

/// A signed-in phone whose Mac is a sample world.
class SamplePhoneSession(final JourneyWorld _world) implements PhoneSession {
  @override
  LocalRunRegistry get localRunRegistry => _world.runRegistry;

  @override
  bool get isSignedIn => true;

  @override
  ValueListenable<ServerUnreachableCause?> get whyMacIsUnreachable =>
      ValueNotifier(null);

  @override
  DeployTrigger deployTrigger({void Function()? onSessionEnded}) =>
      _world.trigger(isPhone: true);

  @override
  Future<void> restore() async {}

  @override
  Future<void> signIn(String password) async {}

  @override
  Future<void> signOut() async {}

  @override
  void close() {}
}
