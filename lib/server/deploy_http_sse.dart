import 'dart:async';
import 'dart:convert';

import 'package:shelf/shelf.dart';

/// Answers that are a stream of server-sent events.
abstract final class DeployHttpSse() {
  /// So often that a reader can take a few missing ones for a dead connection,
  /// which a phone that changed networks is not otherwise told of.
  static const signOfLifeEvery = Duration(seconds: 10);

  /// A comment, which readers of events skip.
  static final List<int> _signOfLife = utf8.encode(': still here\n\n');

  /// Each of [events] is whole, its blank line included.
  static Response of(Stream<List<int>> events) => Response.ok(
    _withSignsOfLife(events),
    headers: const {
      'Content-Type': 'text/event-stream',
      'Cache-Control': 'no-cache',
      'Connection': 'keep-alive',
    },
    // shelf_io buffers streamed bodies by default; that stalls events.
    context: const {'shelf.io.buffer_output': false},
  );

  static Stream<List<int>> _withSignsOfLife(Stream<List<int>> events) {
    late final StreamController<List<int>> answered;
    late final StreamSubscription<List<int>> reading;
    late final Timer signsOfLife;
    answered = StreamController(
      onListen: () {
        answered.add(_signOfLife);
        signsOfLife = Timer.periodic(signOfLifeEvery, (_) {
          // To a slow reader they would pile up, and say nothing new.
          if (!answered.isPaused) answered.add(_signOfLife);
        });
        reading = events.listen(
          answered.add,
          onError: answered.addError,
          onDone: () {
            signsOfLife.cancel();
            unawaited(answered.close());
          },
        );
      },
      onPause: () => reading.pause(),
      onResume: () => reading.resume(),
      onCancel: () {
        signsOfLife.cancel();
        return reading.cancel();
      },
    );
    return answered.stream;
  }
}
