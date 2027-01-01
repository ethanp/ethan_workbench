// Not a `_test.dart` file: only `workbench journeys` runs it, naming it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workbench/app_identity.dart';
import 'package:workbench/journeys/journey.dart';
import 'package:workbench/phone/phone_home.dart';
import 'package:workbench/server/mac_home_tabs.dart';

import 'journey_worlds.dart';
import 'sample_phone_session.dart';

void main() {
  testWidgets('journey host', timeout: Timeout.none, (tester) async {
    final Clock pumpedClock = clock;
    final DateTime pumpedFrom = pumpedClock.now();
    await withClock(
      Clock(
        () => screenshotMoment.add(pumpedClock.now().difference(pumpedFrom)),
      ),
      () => _hostJourney(tester),
    );
  });
}

Future<void> _hostJourney(WidgetTester tester) async {
  final Map<String, String> environment = Platform.environment;
  final JourneySize size = JourneySize.values.byName(
    environment['JOURNEY_SIZE']!,
  );
  final Directory scratch = Directory.systemTemp.createTempSync('world');
  addTearDown(() => scratch.deleteSync(recursive: true));
  // Whatever the app keeps goes with the world.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => scratch.path,
  );
  SharedPreferences.setMockInitialValues({});
  dotenv.loadFromString(
    envString: 'FEEDBACK_PASSWORD=sample\nSERVER_HOST_LAN=nucbox.test',
  );
  final JourneyWorld world = await JourneyWorld.named(
    tester,
    environment['JOURNEY_WORLD']!,
  );
  final Widget home = size.isPhone
      ? PhoneHome(
          session: SamplePhoneSession(world),
          feedbackService: world.feedbackService,
        )
      : MacHomeTabs(
          feedbackService: world.feedbackService,
          trigger: world.trigger(isPhone: false),
          localRunRegistry: world.runRegistry,
          serverTab: const Center(child: Text('No server in the sample world')),
        );
  await ERenderedScreen.show(
    tester,
    screen: EScreenFixture(
      name: 'journey ${size.name}',
      logicalSize: Size(size.width, size.height),
      pixelRatio: size.pixelRatio,
      platform: size.isPhone ? TargetPlatform.iOS : TargetPlatform.macOS,
      textScale: size.textScale,
    ),
    home: home,
    // The app's own shell, which is where feedback is sent from.
    wrapApp: (_) => EAppWithFeedback(
      displayName: AppIdentity.displayName,
      feedbackService: world.feedbackService,
      home: home,
    ),
    body: (rendered) => _JourneyCommands(tester, rendered, world).serve(),
  );
}

/// Carries out the commands of one evaluator, a JSON object per line, and
/// answers each with what the screen shows afterwards.
class _JourneyCommands(
  final WidgetTester _tester,
  final ERenderedScreen _rendered,
  final JourneyWorld _world,
) {
  static const _idleLimit = Duration(minutes: 5);
  var _shots = 0;

  Future<void> serve() async {
    final SemanticsHandle semantics = _tester.ensureSemantics();
    final ServerSocket server = (await _tester.runAsync(
      () => ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    final File portFile = File(Platform.environment['JOURNEY_PORT_FILE']!);
    portFile.writeAsStringSync('${server.port}');
    final StreamIterator<Socket> connections = (await _tester.runAsync(
      () async => StreamIterator(server),
    ))!;
    var isQuitting = false;
    while (!isQuitting) {
      final Socket? connection = await _tester.runAsync<Socket?>(
        () async => await connections.moveNext().timeout(_idleLimit)
            ? connections.current
            : null,
      );
      if (connection == null) break;
      final String line = (await _tester.runAsync(
        () =>
            utf8.decoder.bind(connection).transform(const LineSplitter()).first,
      ))!;
      final command = jsonDecode(line) as Map<String, dynamic>;
      isQuitting = command['do'] == 'quit';
      Map<String, Object?> reply;
      try {
        reply = isQuitting ? {} : await _carryOut(command);
      } on Object catch (problem) {
        reply = {'error': '$problem'};
      }
      await _tester.runAsync(() async {
        connection.writeln(jsonEncode(reply));
        await connection.flush();
        await connection.close();
      });
    }
    await _tester.runAsync(server.close);
    semantics.dispose();
    await _tester.pumpWidget(const SizedBox());
  }

  Future<Map<String, Object?>> _carryOut(Map<String, dynamic> command) async {
    final double ratio = _tester.view.devicePixelRatio;
    final stopwatch = Stopwatch()..start();
    Map<String, Object?>? target;
    switch (command['do']) {
      case 'look':
        break;
      case 'idle':
        return {'framesIn10s': await _framesScheduledIdle()};
      case 'tap':
        final point = Offset(
          (command['x'] as num) / ratio,
          (command['y'] as num) / ratio,
        );
        target = _targetAt(point);
        await _tester.tapAt(point);
      case 'tapTarget':
        final String words = _withoutCounts(command['label'] as String);
        final _TapNode? node = _tapNodes()
            .where((node) => _withoutCounts(node.label) == words)
            .elementAtOrNull(command['index'] as int);
        if (node == null) throw StateError('No "$words" to press here');
        await _tester.tapAt(node.area.center);
      case 'scroll':
        await _tester.dragFrom(
          Offset((command['x'] as num) / ratio, (command['y'] as num) / ratio),
          Offset(0, -(command['down'] as num) / ratio),
        );
      case 'threeFingerHold':
        final Offset center =
            _tester.view.physicalSize.center(Offset.zero) / ratio;
        final List<TestGesture> fingers = [
          for (var finger = 0; finger < 3; finger++)
            await _tester.startGesture(center + Offset(40.0 * finger - 40, 0)),
        ];
        await _tester.pump(const Duration(seconds: 2));
        for (final finger in fingers) {
          await finger.up();
        }
      case 'type':
        _tester.testTextInput.enterText(command['text'] as String);
      default:
        throw ArgumentError('Unknown command ${command['do']}');
    }
    final int settledAfterMs = await _settle();
    final int computedMs = stopwatch.elapsedMilliseconds;
    final List<File> pictures = await _rendered.capture('shot_${++_shots}');
    final File kept = pictures.single.copySync(
      '${Platform.environment['JOURNEY_PICTURE_DIR']}/shot_$_shots.png',
    );
    return {
      'picture': kept.path,
      'screen': _screenName(),
      'effects': _world.effects,
      'memoryMB': ProcessInfo.currentRss ~/ (1024 * 1024),
      'target': ?target,
      'text': _visibleText(),
      'settledAfterMs': settledAfterMs,
      'computedMs': computedMs,
    };
  }

  /// How many of the next hundred tenths of a second want a frame with
  /// nobody touching anything.
  Future<int> _framesScheduledIdle() async {
    var frames = 0;
    for (var tenth = 0; tenth < 100; tenth++) {
      await _tester.pump(const Duration(milliseconds: 100));
      if (_tester.binding.hasScheduledFrame) frames++;
    }
    return frames;
  }

  /// The headings on screen, which say where in the app this is.
  String _screenName() => _tester
      .widgetList<EAppHeader>(find.byType(EAppHeader))
      .map((header) => header.title)
      .join(' + ');

  /// How long the screen kept drawing, in screen time; two seconds at most.
  Future<int> _settle() async {
    var frames = 0;
    do {
      await _tester.pump(const Duration(milliseconds: 100));
      frames++;
      // Lets what waits on a file or the service finish.
      await _tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    } while (_tester.binding.hasScheduledFrame && frames < 20);
    await _tester.loadImages();
    return frames * 100;
  }

  /// What a tap at [point] presses, named so that a replay can find it again
  /// after the layout moves.
  Map<String, Object?> _targetAt(Offset point) {
    final List<_TapNode> nodes = _tapNodes();
    final List<_TapNode> under =
        nodes.where((node) => node.area.contains(point)).toList()
          ..sort((first, second) => first.size.compareTo(second.size));
    if (under.isEmpty) return {'label': '', 'index': 0};
    final _TapNode pressed = under.first;
    return {
      'label': pressed.label,
      'index': nodes
          .where(
            (node) =>
                _withoutCounts(node.label) == _withoutCounts(pressed.label),
          )
          .toList()
          .indexOf(pressed),
    };
  }

  /// A badge's count is not part of what a thing is called.
  String _withoutCounts(String label) =>
      label.split('\n').where((line) => int.tryParse(line) == null).join('\n');

  List<_TapNode> _tapNodes() {
    final nodes = <_TapNode>[];
    _visitSemantics((data, area) {
      if (data.hasAction(SemanticsAction.tap)) {
        nodes.add(
          _TapNode(
            [
              data.label,
              data.tooltip,
              data.hint,
              data.value,
            ].where((words) => words.isNotEmpty).join(' | '),
            area,
          ),
        );
      }
    });
    return nodes;
  }

  List<String> _visibleText() {
    final words = <String>[];
    _visitSemantics((data, area) {
      for (final text in [data.label, data.value, data.tooltip]) {
        if (text.isNotEmpty) words.add(text);
      }
    });
    return words;
  }

  /// Every semantics node on screen, with its area in logical pixels.
  void _visitSemantics(void Function(SemanticsData data, Rect area) visit) {
    final double ratio = _tester.view.devicePixelRatio;
    final Rect window = Offset.zero & (_tester.view.physicalSize / ratio);
    void walk(SemanticsNode node, Matrix4 toRoot) {
      final Matrix4 transform = node.transform == null
          ? toRoot
          : toRoot.multiplied(node.transform!);
      final Rect physical = MatrixUtils.transformRect(transform, node.rect);
      final area = Rect.fromLTRB(
        physical.left / ratio,
        physical.top / ratio,
        physical.right / ratio,
        physical.bottom / ratio,
      );
      final SemanticsData data = node.getSemanticsData();
      if (!data.flagsCollection.isHidden && area.overlaps(window)) {
        visit(data, area);
      }
      node.visitChildren((child) {
        walk(child, transform);
        return true;
      });
    }

    walk(
      _tester
          .binding
          .renderViews
          .first
          .owner!
          .semanticsOwner!
          .rootSemanticsNode!,
      Matrix4.identity(),
    );
  }
}

class const _TapNode(final String label, final Rect area) {
  double get size => area.width * area.height;
}
