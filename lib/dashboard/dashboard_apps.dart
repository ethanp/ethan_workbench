import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_trigger.dart';
import '../mac_status/mac_status_kind.dart';
import '../projects/project_app_icon_tile.dart';

const _log = ELogger('DashboardApps');

/// Each app's icon and a color in the hue of it, by which the Dashboard's bars
/// and charts tell apps apart. Empty until [load] has read them.
class DashboardApps({required final DeployTrigger trigger})
    extends ChangeNotifier {
  this {
    // The Mac has every icon from the start.
    if (trigger.statusUpdates.readsFromMac) return;
    _iconsArriving = trigger.statusUpdates
        .changes({MacStatusKind.projects}, pollEvery: Duration.zero)
        .listen((_) => unawaited(load()));
  }

  StreamSubscription<void>? _iconsArriving;

  /// For a shared package, which has no icon.
  static const _colorsWithoutIcon = [
    Color(0xFF8FA3C4),
    Color(0xFFB7A68C),
    Color(0xFF7FB6A8),
  ];

  final Map<String, Uint8List> _icons = {};
  final Map<String, Color> _colors = {};
  bool _isDisposed = false;

  Uint8List? iconOf(String app) => _icons[app];

  Color colorOf(String app) =>
      _colors[app] ??
      _colorsWithoutIcon[app.codeUnits.fold(0, (sum, unit) => sum + unit) %
          _colorsWithoutIcon.length];

  /// Without the Mac the apps keep their names and have no icons.
  Future<void> load() async {
    try {
      for (final project in await trigger.listProjects()) {
        if (project.iconPngBytes case final icon?) {
          _icons.putIfAbsent(project.appName, () => icon);
        }
      }
      for (final MapEntry(key: app, value: icon) in _icons.entries) {
        // The tint of its name is too pale to tell areas apart by.
        _colors[app] = HSLColor.fromColor(
          await ProjectAppIconTile.titleColor(icon),
        ).withSaturation(0.8).withLightness(0.68).toColor();
      }
    } on Exception catch (error, stackTrace) {
      _log.warn('Could not read the app icons', error, stackTrace);
    }
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_iconsArriving?.cancel());
    super.dispose();
  }
}
