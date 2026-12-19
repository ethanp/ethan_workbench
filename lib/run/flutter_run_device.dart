import '../deploy/deploy_platform.dart';
import 'connected_iphone.dart';
import 'me_sim_iphone_simulator.dart';

/// Where a local `flutter run` should launch.
class const FlutterRunDevice._({
  /// Stable identity for UI / session matching (`macos`, `meSim`, `iphone`).
  required final String key,

  /// Short label for plates and status copy.
  required final String label,

  /// The device's name in the RUN column (`Mac`, `Simulator`, `iPhone`).
  required final String runColumnName,

  /// Which platform build directory this device builds into. The iPhone and
  /// the Simulator both build [DeployPlatform.ios].
  required final DeployPlatform platform,

  /// Argument for `flutter run -d` when [prepareDeviceId] is null.
  required final String flutterDeviceId,

  /// The app's VM service lives on another device: `flutter run` prints a
  /// host forward, and reattach must pass the device's own URI.
  final bool vmServiceIsForwarded = false,

  /// Boots / resolves the real device id (e.g. simulator UDID) before run.
  final Future<String> Function()? prepareDeviceId,
}) {
  static const macos = FlutterRunDevice._(
    key: 'macos',
    label: 'macOS',
    runColumnName: 'Mac',
    platform: DeployPlatform.macos,
    flutterDeviceId: 'macos',
  );

  static final meSim = FlutterRunDevice._(
    key: MeSimIphoneSimulator.simulatorName,
    label: MeSimIphoneSimulator.simulatorName,
    runColumnName: 'Simulator',
    platform: DeployPlatform.ios,
    flutterDeviceId: MeSimIphoneSimulator.simulatorName,
    vmServiceIsForwarded: true,
    prepareDeviceId: MeSimIphoneSimulator.ensureBootedDeviceId,
  );

  static final iphone = FlutterRunDevice._(
    key: 'iphone',
    label: 'iPhone',
    runColumnName: 'iPhone',
    platform: DeployPlatform.ios,
    flutterDeviceId: 'iphone',
    vmServiceIsForwarded: true,
    prepareDeviceId: ConnectedIphone.deviceId,
  );

  static final all = [macos, meSim, iphone];

  static FlutterRunDevice? forKey(String key) {
    for (final device in all) {
      if (device.key == key) return device;
    }
    return null;
  }

  Future<String> resolveFlutterDeviceId() async {
    final prepare = prepareDeviceId;
    if (prepare != null) return prepare();
    return flutterDeviceId;
  }

  @override
  bool operator ==(Object other) =>
      other is FlutterRunDevice && other.key == key;

  @override
  int get hashCode => key.hashCode;
}
