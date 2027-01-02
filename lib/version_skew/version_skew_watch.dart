import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';

import 'known_names.dart';
import 'workbench_version.dart';

const _log = ELogger('VersionSkew');

/// A program of Workbench, as a sentence about its version names it.
enum WorkbenchProgram({
  required final String whose,

  /// What brings it up to date.
  required final String update,
}) {
  iphoneApp(whose: "this iPhone's", update: 'Install the new version.'),
  mac(whose: "the Mac's", update: 'Install the new version on the Mac.'),

  /// As this Mac's own window tells it from [daemon].
  macApp(
    whose: "this window's",
    update: 'Install the new version and reopen Workbench.',
  ),
  daemon(whose: "the daemon's", update: 'Restart the daemon.'),
  homeServer(
    whose: "the home server's",
    update: 'Deploy the new version there.',
  ),
}

/// Two programs of Workbench that differ in version, in a way that showed.
class const VersionSkew({
  required final WorkbenchProgram older,
  required final WorkbenchProgram newer,
}) {
  /// For a screen that leaves something out.
  String get notice => _sentence('some things are not shown');

  /// For an answer that could not be read at all.
  String get reason => _sentence('its answer could not be read');

  String _sentence(String consequence) =>
      "${older.whose.capitalize} Workbench is older than ${newer.whose}, so "
      '$consequence. ${older.update}';

  @override
  bool operator ==(Object other) =>
      other is VersionSkew && other.older == older && other.newer == newer;

  @override
  int get hashCode => Object.hash(older, newer);
}

/// An answer that arrived whole and could not be read.
class const UnreadableAnswer({
  required final WorkbenchProgram writer,
  required final Object cause,

  /// Null when the versions are the same, or either is not known: then it is
  /// an ordinary error.
  final VersionSkew? skew,
}) implements Exception {
  @override
  String toString() =>
      skew?.reason ??
      '${writer.whose.capitalize} answer could not be read: $cause';
}

/// Who answers this app.
enum AnswerWriter() {
  /// The daemon, or the app that serves in its place.
  mac,

  /// The feedback service.
  homeServer,
}

/// Compares this app's version with those of the programs that answer it, and
/// reads what they answer so that a difference leaves things out instead of
/// failing.
class VersionSkewWatch({
  required final WorkbenchProgram reader,
  final WorkbenchVersion? Function() ownVersion = _running,
}) {
  /// The app's own. Tests put theirs in its place.
  static VersionSkewWatch ofThisApp = VersionSkewWatch(
    reader: Platform.isMacOS
        ? WorkbenchProgram.macApp
        : WorkbenchProgram.iphoneApp,
  );

  static WorkbenchVersion? _running() => WorkbenchVersion.running;

  final Map<AnswerWriter, WorkbenchVersion> _versionByWriter = {};

  /// Whose answers held something this app could not show.
  final Set<AnswerWriter> _showedIn = {};
  final _shown = ValueNotifier<VersionSkew?>(null);

  /// Set from the first thing left out until the versions are the same, so that
  /// it does not come and go with what each answer happens to hold.
  ValueListenable<VersionSkew?> get shown => _shown;

  /// Takes in the version that the headers of an answer state.
  void heardHeaders(AnswerWriter writer, Map<String, String> headers) => _heard(
    writer,
    WorkbenchVersion.tryParse(headers[WorkbenchVersion.headerName]),
  );

  void _heard(AnswerWriter writer, WorkbenchVersion? version) {
    if (version == null) {
      _versionByWriter.remove(writer);
    } else {
      _versionByWriter[writer] = version;
    }
    _showSkew();
  }

  /// What [read] makes of an answer of [writer]. Throws [UnreadableAnswer] for
  /// whatever keeps it from being read, an [Error] included. [writtenBy] is for
  /// a stored report: the version it was [WorkbenchVersion.stamped] with.
  T read<T>(
    AnswerWriter writer,
    T Function() read, {
    WorkbenchVersion? writtenBy,
  }) {
    if (writtenBy != null) _heard(writer, writtenBy);
    final reading = AnswerReading();
    try {
      final T answer = reading.during(read);
      if (reading.unknownNames.isNotEmpty) {
        _log.log('Left out: ${reading.unknownNames.toSet().join(', ')}');
        _noteShown(writer);
      }
      return answer;
    } catch (error, stackTrace) {
      _log.warn('Could not read an answer', error, stackTrace);
      _noteShown(writer);
      Error.throwWithStackTrace(
        UnreadableAnswer(
          writer: _program(writer),
          cause: error,
          skew: _skewWith(writer),
        ),
        stackTrace,
      );
    }
  }

  void _noteShown(AnswerWriter writer) {
    _showedIn.add(writer);
    _showSkew();
  }

  void _showSkew() {
    _showedIn.removeWhere((writer) => _skewWith(writer) == null);
    _shown.value = AnswerWriter.values
        .where(_showedIn.contains)
        .map(_skewWith)
        .firstOrNull;
  }

  VersionSkew? _skewWith(AnswerWriter writer) {
    final WorkbenchVersion? own = ownVersion();
    final WorkbenchVersion? theirs = _versionByWriter[writer];
    if (own == null || theirs == null || own == theirs) return null;
    final WorkbenchProgram program = _program(writer);
    return own.compareTo(theirs) < 0
        ? VersionSkew(older: reader, newer: program)
        : VersionSkew(older: program, newer: reader);
  }

  WorkbenchProgram _program(AnswerWriter writer) => switch (writer) {
    AnswerWriter.homeServer => WorkbenchProgram.homeServer,
    AnswerWriter.mac =>
      reader == WorkbenchProgram.macApp
          ? WorkbenchProgram.daemon
          : WorkbenchProgram.mac,
  };

  /// For an error report: each version, or that it is not known.
  List<String> get reportLines => [
    _reportLine(reader, ownVersion()),
    for (final writer in AnswerWriter.values)
      _reportLine(_program(writer), _versionByWriter[writer]),
  ];

  String _reportLine(WorkbenchProgram program, WorkbenchVersion? version) =>
      "${program.whose.capitalize} Workbench: ${version?.caption ?? 'version not known'}";
}
