import '../tooling/build_log_chatter.dart';

/// Drops noise from `flutter run` output before it reaches the run log:
/// simulator system chatter (including the engine's frame-time clamping
/// warnings), tool output in [BuildLogChatter], `flutter run`'s
/// own banners (launching, Impeller, file sync, the key commands list, VM
/// service and DevTools URLs: the workbench has buttons for the commands and
/// captures the URLs itself), the `flutter: ` prefix on every line the app
/// prints, and `<asynchronous suspension>` markers between stack frames. Stack
/// frames are indented under the log entry they belong to, so a warning reads
/// as one block an agent can be handed as is. What is left is the build
/// result, reloads and restarts, and what the app logs.
///
/// Works on whole lines; a partial line is held only while it could still turn
/// out to be noise or app output, so prompts and spinners stay live.
class RunLogNoiseFilter() {
  /// `flutter run` puts this before every line the app prints.
  static const _appPrintPrefix = 'flutter: ';
  static const _asyncSuspensionMarker = '<asynchronous suspension>';

  /// `#3      DeployServerClient.fetchActiveJob (package:…:182:22)`.
  static final _stackFrameLine = RegExp(r'^\s*#(\d+)\s+(.+)\n$');

  /// Shortcuts' sandbox bookkeeping, e.g.
  /// `-[WFIsolatedShortcutRunner init] Taking sandbox extensions for execution`.
  static final _shortcutsRunnerLine = RegExp(r'^-\[WF\w+ ');

  /// Opens the App Intents indexing report printed when an app installs.
  static final _appIntentsIndexingStart = RegExp(r'^Indexing for request: ');
  static final _appIntentsIndexingCount = RegExp(
    r'^(Indexed|Errored|Skipped): ',
  );
  static final _appIntentsIndexingErrored = RegExp(r'^Errored: (\d+)');
  static final _appIntentsIndexingFinished = RegExp(r'^Finished in ([\d.]+)s');

  /// The iOS simulator's vsync timestamps jitter backwards by a few
  /// microseconds and the engine clamps them, logging this each time. It says
  /// nothing about the app.
  static final _simulatorFrameTimeClampLine = RegExp(
    r'^\[ERROR:flutter/lib/ui/window/platform_configuration\.cc\(\d+\)\] '
    r'Reported frame time is older than the last one; clamping\.',
  );

  static final _flutterRunBannerLines = [
    RegExp(r'^Launching .+ in (debug|profile|release) mode\.\.\.$'),
    RegExp(r'^\[IMPORTANT:flutter/shell/.+\] Using the Impeller rendering'),
    RegExp(r'^Syncing files to device .+\.\.\.'),
    RegExp(r'^A Dart VM Service on .+ is available at: '),
    RegExp(r'^The Flutter DevTools debugger and profiler on .+ is available'),
  ];
  static const _keyCommandsListStart = 'Flutter run key commands.';

  static const _noiseOpeners = [
    '-[WF',
    '[ERROR:flutter/lib/ui/window/platform_configuration.cc(',
    'Indexing for request: ',
    _appPrintPrefix,
    _asyncSuspensionMarker,
    ...BuildLogChatter.openers,
    'Launching ',
    '[IMPORTANT:',
    'Syncing files to device ',
    _keyCommandsListStart,
    'A Dart VM Service on ',
    'The Flutter DevTools ',
  ];

  String _heldPartialLine = '';
  bool _emittedStartOfCurrentLine = false;
  bool _inAppIntentsIndexing = false;
  int _appIntentsIndexingErrors = 0;
  bool _inKeyCommandsList = false;

  /// `flutter run` sets its banners apart with blank lines; once the banner is
  /// dropped, the blank line after it would only leave a gap.
  bool _dropsNextBlankLine = false;

  void reset() {
    _heldPartialLine = '';
    _emittedStartOfCurrentLine = false;
    _inAppIntentsIndexing = false;
    _appIntentsIndexingErrors = 0;
    _inKeyCommandsList = false;
    _dropsNextBlankLine = false;
  }

  /// The part of [chunk] worth showing; empty when it was all noise.
  String meaningfulText(String chunk) {
    final meaningful = StringBuffer();
    var remaining = chunk;
    while (remaining.isNotEmpty) {
      final newlineIndex = remaining.indexOf('\n');
      if (newlineIndex < 0) {
        meaningful.write(_partialLine(remaining));
        break;
      }
      meaningful.write(_completeLine(remaining.substring(0, newlineIndex + 1)));
      remaining = remaining.substring(newlineIndex + 1);
    }
    return meaningful.toString();
  }

  String _partialLine(String fragment) {
    if (_emittedStartOfCurrentLine) return fragment;
    final candidate = _heldPartialLine + fragment;
    if (_inAppIntentsIndexing ||
        _inKeyCommandsList ||
        _couldOpenNoise(candidate)) {
      _heldPartialLine = candidate;
      return '';
    }
    _heldPartialLine = '';
    _emittedStartOfCurrentLine = true;
    return candidate;
  }

  String _completeLine(String lineEndingInNewline) {
    if (_emittedStartOfCurrentLine) {
      _emittedStartOfCurrentLine = false;
      return lineEndingInNewline;
    }
    final line = _heldPartialLine + lineEndingInNewline;
    _heldPartialLine = '';
    return _keptLine(line);
  }

  String _keptLine(String printedLine) {
    final line = printedLine.startsWith(_appPrintPrefix)
        ? printedLine.substring(_appPrintPrefix.length)
        : printedLine;
    if (_isChatterOrBanner(line)) {
      _dropsNextBlankLine = true;
      return '';
    }
    _dropsNextBlankLine = false;
    if (_appIntentsIndexingStart.hasMatch(line)) {
      _inAppIntentsIndexing = true;
      _appIntentsIndexingErrors = 0;
      return '';
    }
    if (!_inAppIntentsIndexing) return _stackFrameIndentedUnderEntry(line);
    final erroredMatch = _appIntentsIndexingErrored.firstMatch(line);
    if (erroredMatch != null) {
      _appIntentsIndexingErrors = int.parse(erroredMatch.group(1)!);
    }
    if (_appIntentsIndexingCount.hasMatch(line)) return '';
    final finishedMatch = _appIntentsIndexingFinished.firstMatch(line);
    if (finishedMatch == null) return line;
    _inAppIntentsIndexing = false;
    if (_appIntentsIndexingErrors == 0) return '';
    return 'App Intents indexing: $_appIntentsIndexingErrors errored '
        '(${finishedMatch.group(1)}s)\n';
  }

  /// Advances the key commands list state: the list runs from its header to
  /// the next blank line.
  bool _isChatterOrBanner(String line) {
    final String lineText = line.trimRight();
    if (lineText.isEmpty) {
      final bool endsKeyCommandsList = _inKeyCommandsList;
      _inKeyCommandsList = false;
      return endsKeyCommandsList || _dropsNextBlankLine;
    }
    if (_inKeyCommandsList) return true;
    if (lineText == _keyCommandsListStart) {
      _inKeyCommandsList = true;
      return true;
    }
    return _shortcutsRunnerLine.hasMatch(line) ||
        _simulatorFrameTimeClampLine.hasMatch(lineText) ||
        BuildLogChatter.covers(lineText) ||
        _flutterRunBannerLines.any(
          (bannerLine) => bannerLine.hasMatch(lineText),
        );
  }

  static String _stackFrameIndentedUnderEntry(String line) {
    if (line.trim() == _asyncSuspensionMarker) return '';
    final frameMatch = _stackFrameLine.firstMatch(line);
    if (frameMatch == null) return line;
    return '  #${frameMatch.group(1)} ${frameMatch.group(2)}\n';
  }

  static bool _couldOpenNoise(String partialLine) => _noiseOpeners.any(
    (opener) =>
        partialLine.startsWith(opener) || opener.startsWith(partialLine),
  );
}
