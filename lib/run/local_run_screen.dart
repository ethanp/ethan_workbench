import 'dart:async';
import 'dart:math' as math;

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../phone/mac_presence.dart';
import '../phone/server_request_exception.dart';
import 'flutter_run_exception.dart';
import 'local_flutter_run.dart';
import 'local_run_controls.dart';
import 'local_run_state.dart';

/// Live local-run status, commands, and log. Full-screen or Mac side rail.
class const LocalRunDetail({
  super.key,
  required final LocalRunControls session,

  /// Side-rail run detail (no scaffold).
  final bool inSideRail = false,
}) extends StatefulWidget {
  @override
  State<LocalRunDetail> createState() => _LocalRunDetailState();
}

class _LocalRunDetailState() extends State<LocalRunDetail> {
  /// Below this the four segments show icons only; tooltips keep the names.
  static const _actionLabelsMinWidth = 380.0;

  /// Below this, status and actions scroll instead of squeezing the log.
  static const _minRunLogHeight = 160.0;

  late LocalRunState _state;
  StreamSubscription<LocalRunState>? _subscription;

  /// Cleared once the run is no longer reattached, so the next Workbench
  /// restart shows the note again.
  bool _reattachNoteDismissed = false;

  bool get _showsReattachNote => _state.reattached && !_reattachNoteDismissed;

  @override
  void initState() {
    super.initState();
    _listenToSession();
  }

  @override
  void didUpdateWidget(covariant LocalRunDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.session, widget.session)) return;
    _reattachNoteDismissed = false;
    unawaited(_subscription?.cancel());
    _listenToSession();
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  void _listenToSession() {
    _state = widget.session.state;
    _subscription = widget.session.updates.listen((state) {
      if (!mounted) return;
      setState(() {
        _state = state;
        if (!state.reattached) _reattachNoteDismissed = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.inSideRail) return _sideRailBody();
    return EScaffoldShell(
      appBar: AppBar(
        title: Text(
          _state.projectAndDeviceLabel,
          style: EText.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: const [FeedbackButton()],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: _runLogBelowScrollingStatus(),
      ),
    );
  }

  Widget _sideRailBody() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ELayout.spaceMd,
        0,
        ELayout.spaceMd,
        ELayout.spaceMd,
      ),
      child: _runLogBelowScrollingStatus(),
    );
  }

  Widget _runLogBelowScrollingStatus() {
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(0, constraints.maxHeight - _minRunLogHeight),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ..._problemNotices(),
                  NeedsMac(child: _actions()),
                  const SizedBox(height: 14),
                  _runLogHeader(),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          _runLog(),
        ],
      ),
    );
  }

  Widget _runLog() {
    return Expanded(
      child: LogConsole(
        log: _state.log,
        emptyMessage: MacPresence.isAway(context)
            ? 'The run log is on the Mac, which is away.'
            : '(waiting for flutter run…)',
        hideLogBeforeLastMatchOf: FlutterRunOutput.sessionResetPattern,
        highlights: _runLogHighlights(),
      ),
    );
  }

  /// Warning and error entries in their level colors; stack frames outside
  /// the app's own package muted, so the frames worth fixing stand out.
  List<LogConsoleHighlight> _runLogHighlights() {
    final String? appPackageName = _state.projectPath?.split('/').last;
    return [
      LogConsoleHighlight(
        pattern: FlutterRunOutput.sessionResetPattern,
        color: EColors.success,
      ),
      LogConsoleHighlight(
        pattern: '|${AppLogLevel.error.tag}|',
        color: EColors.danger,
      ),
      LogConsoleHighlight(
        pattern: '|${AppLogLevel.warning.tag}|',
        color: EColors.warning,
      ),
      LogConsoleHighlight(
        pattern: RegExp(r'^  error: '),
        color: EColors.danger,
        fontWeight: FontWeight.w400,
      ),
      if (appPackageName != null)
        LogConsoleHighlight(
          pattern: RegExp(
            '^  #\\d+ (?!.*package:${RegExp.escape(appPackageName)}/)',
          ),
          color: EColors.textMuted,
          fontWeight: FontWeight.w400,
        ),
    ];
  }

  Widget _runLogHeader() {
    return Row(
      children: [
        Text('Run log', style: EText.cardTitle),
        if (_state.status.isActive && MacPresence.isAway(context)) ...[
          ELayout.hSpace.sm,
          const EStatusChip(label: 'Was running', tone: EStatusTone.muted),
        ],
        const Spacer(),
        NeedsMac(
          child: Tooltip(
            message: _state.infoLogs
                ? 'Streaming the app\'s info log lines into this log'
                : 'Also show the app\'s info log lines (flutter run prints '
                      'only warnings and errors)',
            child: EFilterChip(
              label: 'info logs',
              color: EColors.accentGlow,
              selected: _state.infoLogs,
              compact: true,
              onActivated: () =>
                  _carryOut(() => widget.session.setInfoLogs(!_state.infoLogs)),
            ),
          ),
        ),
      ],
    );
  }

  /// Only what needs attention; the run's status already shows on its tile
  /// in the switcher above.
  List<Widget> _problemNotices() {
    final flutterException = _state.flutterException;
    final bool hasNotice =
        flutterException != null ||
        _showsReattachNote ||
        _state.errorMessage != null ||
        _state.exitCode != null;
    if (!hasNotice) return const [];
    return [
      ESurface(
        kind: ESurfaceKind.panel,
        padding: const EdgeInsets.all(ELayout.spaceMd + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (flutterException != null) _exceptionHighlight(flutterException),
            if (_showsReattachNote) ...[
              const SizedBox(height: 8),
              _reattachNote(),
            ],
            if (_state.errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _state.errorMessage!,
                style: EText.body.medium.copyWith(color: EColors.danger),
              ),
            ],
            if (_state.exitCode != null) ...[
              const SizedBox(height: 8),
              Text('Exit ${_state.exitCode}', style: EText.caption),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
    ];
  }

  Widget _reattachNote() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            _state.readyForKeyCommands
                ? 'Workbench restarted while this app was running — '
                      'reattached; reload is available.'
                : 'Workbench restarted while this app was running. '
                      'Attaching… if reload stays disabled, use Rebuild.',
            style: EText.caption,
          ),
        ),
        InkResponse(
          onTap: () => setState(() => _reattachNoteDismissed = true),
          radius: 12,
          child: const Tooltip(
            message: 'Dismiss',
            child: Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(Icons.close, size: 14, color: EColors.textMuted),
            ),
          ),
        ),
      ],
    );
  }

  Widget _exceptionHighlight(FlutterRunException flutterException) {
    final creatorChain = flutterException.creatorChain;
    final constraints = flutterException.constraints;
    final size = flutterException.size;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _exceptionHeader(flutterException),
        if (creatorChain != null) ...[
          const SizedBox(height: 6),
          Text(
            creatorChain,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: EText.caption.copyWith(color: EColors.textSecondary),
          ),
        ],
        if (constraints != null || size != null) ...[
          const SizedBox(height: 4),
          Text(
            [?constraints, if (size != null) 'size: $size'].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: EText.caption.copyWith(color: EColors.textMuted),
          ),
        ],
      ],
    );
  }

  Widget _exceptionHeader(FlutterRunException flutterException) {
    final details = GestureDetector(
      onLongPress: () => unawaited(_copyExceptionPrompt()),
      child: _exceptionDetails(flutterException),
    );
    final copyButton = IconButton(
      tooltip: 'Copy for an agent',
      onPressed: () => unawaited(_copyExceptionPrompt()),
      icon: const Icon(Icons.copy_rounded),
      color: EColors.danger,
      visualDensity: VisualDensity.compact,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 72) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [details, copyButton],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: details),
            copyButton,
          ],
        );
      },
    );
  }

  Widget _exceptionDetails(FlutterRunException flutterException) {
    final widgetName = flutterException.widget;
    final location = flutterException.displayLocation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widgetName != null || flutterException.assertion != null)
          Text(
            widgetName ?? flutterException.assertion!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: EText.section.copyWith(color: EColors.danger),
          ),
        if (location != null)
          Text(
            location,
            style: EText.mono.copyWith(
              color: EColors.danger,
              fontSize: ELayout.typeSize(12),
            ),
          ),
        if (flutterException.library != null)
          Text(
            flutterException.library!,
            style: EText.caption.copyWith(color: EColors.textMuted),
          ),
      ],
    );
  }

  Future<void> _copyExceptionPrompt() async {
    final flutterException = _state.flutterException;
    if (flutterException == null) return;
    await Clipboard.setData(ClipboardData(text: flutterException.promptText));
    if (!mounted) return;
    context.textSnackBar('Copied for an agent');
  }

  Future<void> _carryOut(Future<void> Function() command) async {
    try {
      await command();
    } on ServerRequestException catch (error) {
      if (mounted) context.textSnackBar(error.message);
    }
  }

  Widget _actions() {
    final bool canKeys = _state.readyForKeyCommands;
    final bool canStop = _state.status.isActive;
    final bool canRebuild =
        _state.projectPath != null &&
        _state.status != LocalRunStatus.starting &&
        _state.status != LocalRunStatus.stopping;
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool showLabels = constraints.maxWidth >= _actionLabelsMinWidth;
        return Container(
          height: 40,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0x0DFFFFFF),
            borderRadius: ELayout.borderRadiusSm,
            border: Border.all(color: const Color(0x14FFFFFF)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _actionSegment(
                accent: EColors.success,
                icon: Icons.bolt_rounded,
                title: 'Reload',
                showLabel: showLabels,
                enabled: canKeys,
                tinted: true,
                onActivated: () => _carryOut(widget.session.reload),
              ),
              _segmentDivider(),
              _actionSegment(
                accent: EColors.warning,
                icon: Icons.restart_alt_rounded,
                title: 'Restart',
                showLabel: showLabels,
                enabled: canKeys,
                onActivated: () => _carryOut(widget.session.restart),
              ),
              _segmentDivider(),
              _actionSegment(
                accent: EColors.accentGlow,
                icon: Icons.replay_circle_filled_rounded,
                title: 'Rebuild',
                showLabel: showLabels,
                enabled: canRebuild,
                onActivated: () => _carryOut(widget.session.rebuild),
              ),
              _segmentDivider(),
              _actionSegment(
                accent: EColors.danger,
                icon: Icons.stop_rounded,
                title: 'Stop',
                showLabel: showLabels,
                enabled: canStop,
                onActivated: () => _carryOut(widget.session.stop),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _segmentDivider() => Center(
    child: Container(width: 1, height: 18, color: const Color(0x14FFFFFF)),
  );

  /// [tinted] gives the segment a soft [accent] gradient wash: the primary
  /// action of the bar.
  Widget _actionSegment({
    required Color accent,
    required IconData icon,
    required String title,
    required bool showLabel,
    required bool enabled,
    required VoidCallback onActivated,
    bool tinted = false,
  }) {
    final segment = Tooltip(
      message: title,
      child: InkWell(
        onTap: enabled ? onActivated : null,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (tinted)
              Positioned.fill(
                child: EDitheredGradient(
                  gradient: LinearGradient(
                    colors: [
                      accent.withValues(alpha: 0.30),
                      accent.withValues(alpha: 0.08),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 15, color: accent),
                if (showLabel) ...[
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: EText.label.small.copyWith(
                        color: EColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
    return Expanded(
      child: enabled ? segment : Opacity(opacity: 0.42, child: segment),
    );
  }
}

/// Full-screen run route (phone / compact).
class const LocalRunScreen({required final LocalRunControls session})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LocalRunDetail(session: session);
}
