import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../workbench_state/workbench_state_folder.dart';
import 'implementation_plan.dart';

class const PlanConflict(final String message) implements Exception;

/// Uses a single atomically replaced file for state and event receipts. The
/// lock serializes daemon writers and survives competing daemon processes.
class ImplementationPlanStore(final Future<Directory> Function() _directory) {
  factory onThisMac() =>
      ImplementationPlanStore(WorkbenchStateFolder.directory);

  static Future<void> _pendingWrite = Future<void>.value();

  Future<_PlanSnapshot> _read(File file) async {
    if (!await file.exists()) return _PlanSnapshot([], {});
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return _PlanSnapshot([
      for (final plan in json['plans'] as List<dynamic>)
        ImplementationPlan.fromJson(plan as Map<String, dynamic>),
    ], (json['receipts'] as Map<String, dynamic>).cast<String, String>());
  }

  Future<List<ImplementationPlan>> list() async {
    final dir = await _directory();
    return (await _read(File(path.join(dir.path, 'implementation_plans.json'))))
        .plans;
  }

  Future<void> apply(Map<String, dynamic> event) async {
    final previousWrite = _pendingWrite;
    final update = previousWrite.then((_) => _commit(event));
    _pendingWrite = update.then<void>((_) {}, onError: (Object _) {});
    await update;
  }

  Future<void> _commit(Map<String, dynamic> event) async {
    final String eventId = _text(event, 'eventId');
    final String planId = _text(event, 'planId');
    final dir = await (await _directory()).create(recursive: true);
    final file = File(path.join(dir.path, 'implementation_plans.json'));
    final lock = await File('${file.path}.lock').open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.exclusive);
      final snapshot = await _read(file);
      final fingerprint = jsonEncode(_canonical(event));
      final receiptKey = jsonEncode([planId, eventId]);
      final prior = snapshot.receipts[receiptKey];
      if (prior != null) {
        if (prior != fingerprint) {
          throw const PlanConflict('Event ID already has a different update.');
        }
        return;
      }

      final index = snapshot.plans.indexWhere((plan) => plan.id == planId);
      final priorPlan = index == -1 ? null : snapshot.plans[index];
      if (event['expectedRevision'] != (priorPlan?.revision ?? 0)) {
        throw const PlanConflict('Plan changed. Read its current revision.');
      }

      final plan = _apply(priorPlan, planId, event);
      if (index == -1) {
        snapshot.plans.add(plan);
      } else {
        snapshot.plans[index] = plan;
      }
      snapshot.receipts[receiptKey] = fingerprint;
      final temporary = File('${file.path}.pending');
      await temporary.writeAsString(
        jsonEncode({'plans': snapshot.plans, 'receipts': snapshot.receipts}),
        flush: true,
      );
      await temporary.rename(file.path);
    } finally {
      await lock.close();
    }
  }

  ImplementationPlan _apply(
    ImplementationPlan? plan,
    String planId,
    Map<String, dynamic> event,
  ) {
    final String action = _text(event, 'action');
    if (action == 'createPlan') {
      if (plan != null) throw const PlanConflict('Plan already exists.');
      return ImplementationPlan(
        id: planId,
        title: _text(event, 'title'),
        objective: _text(event, 'objective'),
        documentPath: _text(event, 'documentPath'),
        revision: 1,
        updatedAt: DateTime.now().toUtc(),
        assignments: _initialAssignments(event),
      );
    }
    if (plan == null) throw const PlanConflict('Plan does not exist.');

    final assignments = plan.assignments.toList();
    final String assignmentId = _text(event, 'assignmentId');
    final index = assignments.indexWhere((item) => item.id == assignmentId);
    if (action == 'register') {
      if (index != -1) {
        throw const PlanConflict('Assignment already exists.');
      }
      assignments.add(_registration(assignmentId, event, assignments));
    } else {
      if (index == -1) throw const PlanConflict('Assignment does not exist.');
      final assignment = assignments[index];
      if ((action == 'start' || action == 'accept') &&
          plan.outstandingPrerequisites(assignment).isNotEmpty) {
        throw const PlanConflict('Assignment has outstanding prerequisites.');
      }
      assignments[index] = _transition(assignment, action, event);
    }
    return ImplementationPlan(
      id: plan.id,
      title: plan.title,
      objective: plan.objective,
      documentPath: plan.documentPath,
      revision: plan.revision + 1,
      updatedAt: DateTime.now().toUtc(),
      assignments: assignments,
    );
  }

  List<ImplementationAssignment> _initialAssignments(
    Map<String, dynamic> event,
  ) {
    final rows = event['assignments'];
    if (rows == null) return const [];
    if (rows is! List<dynamic>) {
      throw const FormatException('assignments must be a list.');
    }
    final assignments = <ImplementationAssignment>[];
    for (final row in rows) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Expected an assignment object.');
      }
      final id = _text(row, 'assignmentId');
      if (assignments.any((assignment) => assignment.id == id)) {
        throw const FormatException('Assignment IDs must be unique.');
      }
      assignments.add(_registration(id, row, assignments));
    }
    return assignments;
  }

  ImplementationAssignment _registration(
    String id,
    Map<String, dynamic> event,
    List<ImplementationAssignment> assignments,
  ) {
    final prerequisites = _strings(event, 'prerequisites');
    if (prerequisites.toSet().length != prerequisites.length ||
        prerequisites.any((id) => !assignments.any((item) => item.id == id))) {
      throw const FormatException(
        'Prerequisites must be existing assignment IDs.',
      );
    }
    return ImplementationAssignment(
      id: id,
      title: _text(event, 'title'),
      track: _text(event, 'track'),
      prerequisites: prerequisites,
    );
  }

  ImplementationAssignment _transition(
    ImplementationAssignment assignment,
    String action,
    Map<String, dynamic> event,
  ) {
    final state = assignment.state;
    final AssignmentState next;
    final fields = assignment.toJson();
    switch (action) {
      case 'start'
          when state == AssignmentState.pending ||
              state == AssignmentState.blocked:
        next = AssignmentState.inProgress;
        fields.addAll({
          'sessionId': _text(event, 'sessionId'),
          'owner': _text(event, 'owner'),
          'revision': _text(event, 'revision'),
          'note': null,
          'needsOwner': false,
        });
      case 'block' when state == AssignmentState.inProgress:
        next = AssignmentState.blocked;
        fields['note'] = _text(event, 'note');
        fields['needsOwner'] = event['needsOwner'] as bool? ?? false;
      case 'submit' when state == AssignmentState.inProgress:
        next = AssignmentState.handoffSubmitted;
        fields['revision'] = _text(event, 'revision');
        fields['reportedTests'] = _text(event, 'reportedTests');
        fields['note'] = event['note'] as String?;
      case 'accept' when state == AssignmentState.handoffSubmitted:
        next = AssignmentState.accepted;
        fields['verifiedTests'] = _text(event, 'verifiedTests');
      case 'reopen'
          when state == AssignmentState.accepted ||
              state == AssignmentState.handoffSubmitted:
        next = AssignmentState.pending;
        fields.addAll({
          'owner': null,
          'sessionId': null,
          'revision': null,
          'note': _text(event, 'note'),
          'reportedTests': null,
          'verifiedTests': null,
          'deployJobIds': <String>[],
        });
      case 'linkDeploy' when state == AssignmentState.accepted:
        next = state;
        fields['deployJobIds'] = {
          ...assignment.deployJobIds,
          _text(event, 'deployJobId'),
        }.toList();
      default:
        throw PlanConflict('Cannot $action an assignment in ${state.name}.');
    }
    fields['state'] = next.name;
    return ImplementationAssignment.fromJson(fields);
  }

  static Object? _canonical(Object? value) {
    if (value case final Map<String, dynamic> map) {
      return {
        for (final key in map.keys.toList()..sort()) key: _canonical(map[key]),
      };
    }
    if (value case final List<dynamic> list) {
      return list.map(_canonical).toList();
    }
    return value;
  }

  static String _text(Map<String, dynamic> event, String key) {
    final value = event[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    throw FormatException('$key must be a nonempty string.');
  }

  static List<String> _strings(Map<String, dynamic> event, String key) {
    if (!event.containsKey(key)) return const [];
    final value = event[key];
    if (value is List<dynamic> && value.every((item) => item is String)) {
      return value.cast<String>();
    }
    throw FormatException('$key must be a list of strings.');
  }
}

class const _PlanSnapshot(
  final List<ImplementationPlan> plans,
  final Map<String, String> receipts,
);
