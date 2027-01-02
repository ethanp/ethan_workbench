import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../factory/factory_command.dart';
import '../hand_over/held_checkout.dart';
import 'json_http.dart';

/// What the software factory runs on this Mac, and stopping it.
class FactoryHttpRoutes({required final FactoryCommand factoryCommand}) {
  void mount(Router router) {
    router
      ..get('/factory', _report)
      ..get('/factory/release-train', _releaseTrain)
      ..get('/factory/test-runs', _testRuns)
      ..get('/factory/timeline', _timeline)
      ..get('/factory/held-checkouts', _heldCheckouts)
      ..post('/factory/hand-over', _handOver)
      ..post('/factory/pause', (_) => _answer(factoryCommand.pause))
      ..post('/factory/resume', (_) => _answer(factoryCommand.resume))
      ..post('/factory/stop', _stop);
  }

  Future<Response> _report(Request request) async =>
      jsonOk(await factoryCommand.rawReport());

  Future<Response> _releaseTrain(Request request) async =>
      jsonOk(await factoryCommand.rawReleaseTrain());

  Future<Response> _testRuns(Request request) async => jsonOk({
    'testRuns': [
      for (final testRun in await factoryCommand.testRuns()) testRun.toJson(),
    ],
  });

  Future<Response> _timeline(Request request) async {
    final DateTime? since = DateTime.tryParse(
      request.url.queryParameters['since'] ?? '',
    );
    if (since == null) {
      return jsonError('since must be a time', status: HttpStatus.badRequest);
    }
    return jsonOk((await factoryCommand.timeline(since: since)).toJson());
  }

  Future<Response> _heldCheckouts(Request request) async => jsonOk({
    'checkouts': [
      for (final checkout in await factoryCommand.heldCheckouts())
        checkout.toJson(),
    ],
  });

  Future<Response> _handOver(Request request) async {
    final checkout = HeldCheckout.fromJson(
      jsonDecode(await request.readAsString()) as Map<String, dynamic>,
    );
    return _answer(() => factoryCommand.handOver(checkout));
  }

  Future<Response> _stop(Request request) async {
    final body =
        jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    return _answer(
      () => factoryCommand.stop(ownerId: body['ownerId'] as String?),
    );
  }

  Future<Response> _answer(Future<void> Function() action) async {
    try {
      await action();
      return jsonOk({'ok': true});
    } on ProcessException catch (error) {
      return jsonError(error.message, status: 500);
    }
  }
}
