import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../cli/workbench_daemon_client.dart';
import 'journey.dart';
import 'journey_controls_server.dart';
import 'journey_looks.dart';
import 'journey_runner.dart';
import 'resource_limits.dart';

/// `workbench journeys ...`
class JourneyCommands(final String appFolder) {
  static const usage = '''
Usage: workbench journeys list
       workbench journeys run [id ...] [--model <model>]
       workbench journeys replay [id ...] [--size phone|narrow|wide]
       workbench journeys review
       workbench journeys resources''';

  Future<void> run(List<String> arguments) async {
    final rest = [...arguments];
    String? option(String name) {
      final int at = rest.indexOf(name);
      if (at < 0) return null;
      final String value = rest[at + 1];
      rest.removeRange(at, at + 2);
      return value;
    }

    final String? model = option('--model');
    final String? sizeName = option('--size');
    if (rest.isEmpty) throw const CommandFailure(usage);
    final String verb = rest.removeAt(0);
    final runner = model == null
        ? JourneyRunner(appFolder)
        : JourneyRunner(appFolder, model: model);
    switch (verb) {
      case 'controls':
        await JourneyControlsServer(
          runFolder: rest[0],
          hostPort: int.parse(rest[1]),
        ).serveStdio();
      case 'list':
        for (final journey in runner.journeys(rest)) {
          stdout.writeln('${journey.id}: ${journey.task}');
        }
      case 'run' || 'replay':
        var isAllRight = true;
        for (final Journey journey in runner.journeys(rest)) {
          stdout.writeln('${journey.id}: $verb');
          if (verb == 'replay' && !runner.hasRecordedPath(journey)) {
            stdout.writeln('  no recorded path: never yet done right');
            isAllRight = false;
            continue;
          }
          final Map<String, Object?> result = verb == 'run'
              ? await runner.tryWithAgent(journey)
              : await runner.replay(
                  journey,
                  size: sizeName == null
                      ? null
                      : JourneySize.values.byName(sizeName),
                );
          isAllRight &= result['right'] == true;
          stdout.writeln(
            '  ${result['right'] == true ? 'right' : 'WRONG'}, '
            '${result['actions']} actions, '
            '${(result['screens'] as List).length} screens, '
            'tokens ${result['tokens']}'
            '${result['brokenAt'] == null ? '' : '\n  broken at ${result['brokenAt']}'}'
            '${(result['missingFacts'] as List).isEmpty ? '' : '\n  missing ${result['missingFacts']}'}'
            '\n  ${result['folder']}',
          );
        }
        if (!isAllRight) exitCode = 1;
      case 'review':
        final looks = model == null
            ? JourneyLooks(appFolder)
            : JourneyLooks(appFolder, model: model);
        stdout.writeln(
          const JsonEncoder.withIndent(
            '  ',
          ).convert(await looks.review(runner.journeys(rest))),
        );
      case 'resources':
        final Map<String, Object?> measured = await JourneyLooks(
          appFolder,
        ).resources();
        stdout.writeln(const JsonEncoder.withIndent('  ').convert(measured));
        final List<String> exceeded = ResourceLimits.read(
          File(path.join(appFolder, 'journeys', 'resources', 'limits.json')),
        ).exceededBy(measured);
        exceeded.forEach(stdout.writeln);
        if (exceeded.isNotEmpty) exitCode = 1;
      default:
        throw const CommandFailure(usage);
    }
  }
}
