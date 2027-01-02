import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'dashboard_history.dart';
import 'dashboard_report.dart';

/// What the apps installed on this Mac take: memory and processor of the open
/// ones, size on disk, and how long each launch took.
class InstalledAppReadings({
  final String applicationsFolder = '/Applications',

  /// Where each app notes its launches, one `{"at":ms,"ms":elapsed}` a line in
  /// `<app>.jsonl`, as `StartupTimeNote` in ethan_ui writes them.
  String? startupFolder,
}) {
  final String startupFolder =
      startupFolder ??
      path.join(
        Platform.environment['HOME']!,
        'Library/Application Support/app_startup_times',
      );

  /// Memory and processor now of each open app of [apps], by subject. [apps]
  /// maps a bundle name such as `finances.app`, in any case, to its subject.
  Future<List<MeasureObservation>> running(
    Map<String, String> apps,
    DateTime now,
  ) async {
    final ProcessResult processes = await Process.run('/bin/ps', [
      '-axo',
      'rss=,%cpu=,command=',
    ]);
    return runningIn('${processes.stdout}', apps, now);
  }

  List<MeasureObservation> runningIn(
    String processList,
    Map<String, String> apps,
    DateTime now,
  ) {
    // A bundle keeps the case it was first installed with.
    final Map<String, String> subjects = {
      for (final MapEntry(key: bundle, value: subject) in apps.entries)
        bundle.toLowerCase(): subject,
    };
    final Map<String, (double, double)> taken = {};
    final row = RegExp(r'^\s*(\d+)\s+([\d.]+)\s+(.*)$');
    for (final line in processList.split('\n')) {
      final RegExpMatch? match = row.firstMatch(line);
      if (match == null) continue;
      final String command = match[3]!;
      if (!command.startsWith('$applicationsFolder/')) continue;
      // The app and the helpers inside its bundle.
      final String bundle = command
          .substring(applicationsFolder.length + 1)
          .split('/')
          .first;
      final String? subject = subjects[bundle.toLowerCase()];
      if (subject == null) continue;
      final (double memory, double processor) = taken[subject] ?? (0, 0);
      taken[subject] = (
        memory + int.parse(match[1]!) / 1024,
        processor + double.parse(match[2]!),
      );
    }
    return [
      for (final MapEntry(key: subject, value: (memory, processor))
          in taken.entries) ...[
        MeasureObservation(
          measure: DashboardMeasure.appMemory,
          subject: subject,
          at: now,
          value: memory,
        ),
        MeasureObservation(
          measure: DashboardMeasure.appProcessor,
          subject: subject,
          at: now,
          value: processor,
        ),
      ],
    ];
  }

  /// The size of each installed app of [apps].
  Future<List<MeasureObservation>> sizes(
    Map<String, String> apps,
    DateTime now,
  ) async {
    final List<MeasureObservation> sizes = [];
    for (final MapEntry(key: bundle, value: subject) in apps.entries) {
      final String folder = path.join(applicationsFolder, bundle);
      if (!Directory(folder).existsSync()) continue;
      final ProcessResult usage = await Process.run('/usr/bin/du', [
        '-sk',
        folder,
      ]);
      final int? kilobytes = int.tryParse('${usage.stdout}'.split('\t').first);
      if (kilobytes == null) continue;
      sizes.add(
        MeasureObservation(
          measure: DashboardMeasure.appSize,
          subject: subject,
          at: now,
          value: kilobytes / 1024,
        ),
      );
    }
    return sizes;
  }

  /// Every launch the apps of [apps] noted.
  List<MeasureObservation> launches(Map<String, String> apps) {
    final List<MeasureObservation> launches = [];
    for (final MapEntry(key: bundle, value: subject) in apps.entries) {
      final notes = File(
        path.join(
          startupFolder,
          '${path.basenameWithoutExtension(bundle)}.jsonl',
        ),
      );
      if (!notes.existsSync()) continue;
      for (final line in notes.readAsLinesSync()) {
        final Map<String, dynamic> note;
        try {
          note = jsonDecode(line) as Map<String, dynamic>;
        } on FormatException {
          // A line the app was cut off while writing.
          continue;
        }
        launches.add(
          MeasureObservation(
            measure: DashboardMeasure.appStartup,
            subject: subject,
            at: DateTime.fromMillisecondsSinceEpoch(note['at'] as int),
            value: (note['ms'] as int) / 1000,
            label: 'Launch',
          ),
        );
      }
    }
    return launches;
  }
}
