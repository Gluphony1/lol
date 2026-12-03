import 'dart:async';

/// Runs one request at a time and discards queued requests superseded by a
/// newer one. The active operation can also check whether it is still current
/// after each asynchronous boundary before committing side effects.
final class LatestSerialExecutor {
  int _generation = 0;
  Future<void> _tail = Future<void>.value();

  int get generation => _generation;

  bool isCurrent(int requestGeneration) => requestGeneration == _generation;

  Future<void> run(Future<void> Function(int generation) operation) {
    final requestGeneration = ++_generation;
    final previous = _tail;
    final completed = Completer<void>();
    _tail = completed.future;
    return _runAfter(
      previous: previous,
      completed: completed,
      generation: requestGeneration,
      operation: operation,
    );
  }

  Future<void> _runAfter({
    required Future<void> previous,
    required Completer<void> completed,
    required int generation,
    required Future<void> Function(int generation) operation,
  }) async {
    try {
      await previous;
      if (!isCurrent(generation)) return;
      await operation(generation);
    } finally {
      completed.complete();
    }
  }
}
