import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:ethan_utils/headless.dart';

import '../feedback/feedback_status.dart';
import '../factory/factory_hold.dart';
import '../feedback/received_feedback.dart';
import '../feedback_service/random_id.dart';
import 'improvement_figures.dart';
import 'self_improvement_status.dart';

const _log = ELogger('SelfImprovement');

/// Files one small improvement at a time while its switch is on, and records
/// what came of each. Plain code throughout: no model runs until a session
/// takes the item it files.
///
/// The daemon's one instance owns [stateFile].
class SelfImprovement({
  required final File stateFile,
  required final ImprovementFigures figures,
  required final Future<List<ReceivedFeedback>> Function() fetchFeedback,
  required final Future<void> Function({
    required String id,
    required String app,
    required String message,
    required DateTime sentAt,
  })
  fileFeedback,

  /// What `claude -p /usage` prints.
  required final Future<String> Function() readUsage,

  /// Why this Mac should take no such work now; null when it may.
  required final Future<String?> Function() reasonMacIsNotFree,
}) {
  /// Passes kept, which is what the next one is told not to try again.
  static const _passesKept = 30;

  /// A reading of the limits holds this long before they are read again.
  static const _limitsHoldFor = Duration(minutes: 15);

  /// Passes in a row that ship nothing: past the first, it files every other
  /// day, and at the second it turns itself off.
  static const _halvesAfterEmpty = 2;
  static const _offAfterEmpty = 4;

  static const _settlesWithin = Duration(days: 7);

  late SelfImprovementStatus _status = stateFile.existsSync()
      ? SelfImprovementStatus.fromJson(
          jsonDecode(stateFile.readAsStringSync()) as Map<String, dynamic>,
        )
      : const SelfImprovementStatus();

  Future<void>? _ticking;
  Future<void>? _readingLimits;

  SelfImprovementStatus get status => _status;

  /// Turning it on also starts the count of passes that shipped nothing anew.
  void switchTo({required bool isOn, required DateTime now}) => _save(
    isOn: isOn,
    turnedOnAt: isOn ? now : _status.turnedOnAt,
    holdingBack: null,
  );

  void _save({
    bool? isOn,
    DateTime? turnedOnAt,
    required String? holdingBack,
    ClaudePlanLimits? limits,
    List<ImprovementPass>? passes,
  }) {
    _status = SelfImprovementStatus(
      isOn: isOn ?? _status.isOn,
      turnedOnAt: turnedOnAt ?? _status.turnedOnAt,
      holdingBack: holdingBack,
      limits: limits ?? _status.limits,
      passes: passes ?? _status.passes,
    );
    stateFile.parent.createSync(recursive: true);
    stateFile.writeAsStringSync(jsonEncode(_status.toJson()));
  }

  /// Reads Claude's limits again unless the last reading is recent. Keeps the
  /// old one when they cannot be read. Calls made meanwhile share the read.
  Future<void> refreshLimits(DateTime now) {
    final DateTime? readAt = _status.limits?.readAt;
    if (readAt != null && now.difference(readAt) < _limitsHoldFor) {
      return Future.value();
    }
    return _readingLimits ??= _readLimits(now)
        .whenComplete(() => _readingLimits = null);
  }

  Future<void> _readLimits(DateTime now) async {
    try {
      final ClaudePlanLimits? limits = ClaudePlanLimits.parse(
        await readUsage(),
        now: now,
      );
      if (limits == null) {
        _log.warn('Claude did not state its plan limits');
        return;
      }
      _save(holdingBack: _status.holdingBack, limits: limits);
    } on Exception catch (error, stackTrace) {
      _log.warn('Could not read the plan limits', error, stackTrace);
    }
  }

  /// Records how filed passes ended, then files the next one if all allows.
  Future<void> tick(DateTime now) =>
      _ticking ??= _tick(now).whenComplete(() => _ticking = null);

  Future<void> _tick(DateTime now) async {
    final bool isAwaitingOutcome = _status.passes.any(
      (pass) => pass.isUnderWay || _isSettling(pass, now),
    );
    if (!_status.isOn && !isAwaitingOutcome) return;
    final List<ReceivedFeedback> feedback = await fetchFeedback();
    await _recordOutcomes(feedback, now);
    if (!_status.isOn) return;
    if (_emptyPassesInARow >= _offAfterEmpty) {
      _save(
        isOn: false,
        holdingBack:
            'Turned itself off: $_offAfterEmpty passes in a row shipped '
            'nothing.',
      );
      return;
    }
    final String? waitReason = await _reasonToWait(feedback, now);
    // The switch may have been turned off while that was being read.
    if (!_status.isOn) return;
    if (waitReason != null) {
      _save(holdingBack: waitReason);
      return;
    }
    await _fileNext(now);
  }

  bool _isSettling(ImprovementPass pass, DateTime now) =>
      pass.hasShipped && now.difference(pass.resolvedAt!) < _settlesWithin;

  int get _emptyPassesInARow => _status.passes
      .takeWhile(
        (pass) =>
            _status.turnedOnAt == null ||
            !pass.filedAt.isBefore(_status.turnedOnAt!),
      )
      .where((pass) => !pass.isUnderWay)
      .takeWhile((pass) => !pass.hasShipped)
      .length;

  Future<void> _recordOutcomes(
    List<ReceivedFeedback> feedback,
    DateTime now,
  ) async {
    final List<ImprovementPass> passes = [];
    for (final pass in _status.passes) {
      final ReceivedFeedback? item = feedback.firstWhereOrNull(
        (each) => each.id == pass.feedbackId,
      );
      if (item == null) {
        // Deleted before it was resolved: nothing came of it.
        passes.add(
          pass.isUnderWay
              ? pass.withOutcome(
                  resolvedAt: now,
                  hasShipped: false,
                  changeSummary: 'Deleted',
                  tokens: null,
                  after: null,
                )
              : pass,
        );
        continue;
      }
      final DateTime? resolvedAt = item.resolvedAt?.toLocal();
      if (resolvedAt == null) {
        passes.add(pass);
        continue;
      }
      final bool hasShipped = item.shippedAt != null;
      passes.add(
        pass.withOutcome(
          resolvedAt: resolvedAt,
          hasShipped: hasShipped,
          changeSummary: item.changeSummary,
          tokens: item.progress?.tokens?.total ?? pass.tokens,
          after: hasShipped
              ? await _figureAfter(pass, resolvedAt, now) ?? pass.after
              : null,
        ),
      );
    }
    _save(holdingBack: _status.holdingBack, passes: passes);
  }

  /// The pass's figure as it reads since it resolved. A count of the code is
  /// read once; a measure over time is read until it has settled.
  Future<double?> _figureAfter(
    ImprovementPass pass,
    DateTime resolvedAt,
    DateTime now,
  ) async {
    final bool isCount =
        pass.area == ImprovementArea.domainDesign ||
        pass.area == ImprovementArea.uiCleanliness;
    if (pass.after != null &&
        (isCount || now.difference(resolvedAt) >= _settlesWithin)) {
      return pass.after;
    }
    final ImprovementFigure? figure =
        (await figures.of(
          pass.area,
          now: now,
          since: resolvedAt,
        )).firstWhereOrNull(
          (each) => each.app == pass.app && each.measure == pass.measure,
        );
    // A count of none is left out of the figures.
    return figure?.value ?? (isCount ? 0 : null);
  }

  /// Cheapest first, so that the limits are read only when all else allows.
  Future<String?> _reasonToWait(
    List<ReceivedFeedback> feedback,
    DateTime now,
  ) async {
    if (_status.passes.any((pass) => pass.isUnderWay)) {
      return 'A pass is under way.';
    }
    if (_status.passes.firstOrNull case final last?) {
      final int daysApart = _emptyPassesInARow >= _halvesAfterEmpty ? 2 : 1;
      final DateTime nextDay = DateTime(
        last.filedAt.year,
        last.filedAt.month,
        last.filedAt.day + daysApart,
      );
      if (now.isBefore(nextDay)) {
        return daysApart == 1
            ? 'One pass a day at most.'
            : 'Every other day, as the last $_halvesAfterEmpty shipped '
                  'nothing.';
      }
    }
    if (feedback.any((item) => item.status == FeedbackStatus.waiting)) {
      return 'Your feedback goes first: some is waiting.';
    }
    if (feedback
            .where((item) => item.status == FeedbackStatus.working)
            .length >=
        FactoryHold.workingFeedbackSessionLimit) {
      return 'Every session bay is taken.';
    }
    if (await reasonMacIsNotFree() case final reason?) return reason;
    await refreshLimits(now);
    return limitsHoldReason(now);
  }

  /// Why Claude's plan limits, as last read, leave no room for work started
  /// unasked; null when they do. Unread or out of date means wait.
  String? limitsHoldReason(DateTime now) {
    final ClaudePlanLimits? limits = _status.limits;
    if (limits == null || now.difference(limits.readAt) >= _limitsHoldFor) {
      return "Claude's plan limits could not be read.";
    }
    return limits.reasonToWait(now);
  }

  Future<void> _fileNext(DateTime now) async {
    final ImprovementFigure? figure = await _worstFigure(now);
    if (figure == null) {
      _save(holdingBack: 'No figure to work from yet.');
      return;
    }
    // Recorded first: a pass filed but not recorded would be filed again.
    final pass = ImprovementPass(
      feedbackId: randomId(),
      area: figure.area,
      app: figure.app,
      measure: figure.measure,
      unit: figure.unit,
      before: figure.value,
      filedAt: now,
    );
    final String message = _itemMessage(figure);
    final List<ImprovementPass> earlier = _status.passes;
    _save(
      holdingBack: 'A pass is under way.',
      passes: [pass, ...earlier].take(_passesKept).toList(),
    );
    try {
      await fileFeedback(
        app: figure.app ?? 'workbench',
        message: message,
        sentAt: now,
        id: pass.feedbackId,
      );
    } on Exception catch (error, stackTrace) {
      _log.warn('Could not file the pass', error, stackTrace);
      _save(holdingBack: 'The pass could not be filed.', passes: earlier);
    }
  }

  /// The area picked longest ago, so that none is starved, and in it the worst
  /// figure, of another app than that area's last pass where there is one.
  Future<ImprovementFigure?> _worstFigure(DateTime now) async {
    DateTime lastPicked(ImprovementArea area) =>
        _status.passes.firstWhereOrNull((pass) => pass.area == area)?.filedAt ??
        DateTime(0);
    final List<ImprovementArea> longestAgoFirst = ImprovementArea.values.sorted(
      (a, b) {
        final int byDate = lastPicked(a).compareTo(lastPicked(b));
        return byDate != 0 ? byDate : a.index - b.index;
      },
    );
    for (final area in longestAgoFirst) {
      final List<ImprovementFigure> worstFirst = (await figures.of(
        area,
        now: now,
      )).sorted((a, b) => b.badness.compareTo(a.badness));
      if (worstFirst.isEmpty) continue;
      final ImprovementPass? lastOfArea = _status.passes.firstWhereOrNull(
        (pass) => pass.area == area,
      );
      return worstFirst.firstWhereOrNull(
            (figure) => lastOfArea == null || figure.app != lastOfArea.app,
          ) ??
          worstFirst.first;
    }
    return null;
  }

  String _itemMessage(ImprovementFigure figure) {
    final String subject = figure.app ?? 'the factory';
    final String unit = figure.unit.isEmpty ? '' : ' ${figure.unit}';
    final List<String> triedBefore = [
      for (final pass in _status.passes)
        if (pass.area == figure.area && pass.app == figure.app)
          '- ${pass.feedbackId}: '
              '${pass.changeSummary ?? 'no summary'}'
              '${pass.hasShipped ? '' : ' (nothing shipped)'}',
    ];
    return [
      'Self-improvement: ${figure.area.title.toLowerCase()} in $subject',
      '',
      'Filed by the factory, as Improve itself is on. Make one small change '
          'that improves this figure, or resolve it saying there is nothing '
          'worth changing.',
      '',
      'Ask me before shipping it: a dialog saying what changed and the figure '
          'before and after, with pictures when it shows on screen. If I say '
          'no, ship nothing and resolve it saying so.',
      '',
      'Figure: ${figure.measure} is ${figure.value.toStringAsFixed(1)}$unit.',
      for (final line in figure.evidence) '- $line',
      if (triedBefore.isNotEmpty) ...[
        '',
        'Tried before. Do not retry what was dropped, vetoed or reverted:',
        ...triedBefore,
      ],
      '',
      'Limits (docs/product/improvement/0_SELF_IMPROVEMENT.md in workbench):',
      '- One small, reversible change; refactoring counts. Behavior stays the '
          'same unless your resolution says how it changed.',
      '- A consequential design choice is asked, not taken.',
      '- Measure before and after on the same data: the figure improves and no '
          'other gets worse (speed, memory, disk, tokens, test time, looks). '
          'Give both numbers in the resolution.',
      '- Run only the tests the change touches.',
      '- Do not change the Improve itself switch, its limits or how it picks. '
          'Never capture Viant or Tagger. File no further feedback for it.',
    ].join('\n');
  }
}
