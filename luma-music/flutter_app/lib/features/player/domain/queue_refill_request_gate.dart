import 'dart:async';

/// Keeps one explicit queue request waiting while an automatic refill finishes.
/// Repeated taps share its result, and the latest tap supplies the revision that
/// must still be current when the deferred request commits.
final class QueueRefillRequestGate<T> {
  DeferredQueueRefill<T>? _pending;

  Future<T> defer(int revision) {
    final pending = _pending;
    if (pending != null) {
      pending.revision = revision;
      return pending.result;
    }
    final request = DeferredQueueRefill<T>._(revision);
    _pending = request;
    return request.result;
  }

  DeferredQueueRefill<T>? take() {
    final pending = _pending;
    _pending = null;
    return pending;
  }

  void cancel(T fallback) {
    final pending = take();
    if (pending != null && !pending.isCompleted) pending.complete(fallback);
  }
}

final class DeferredQueueRefill<T> {
  DeferredQueueRefill._(this.revision);

  int revision;
  final Completer<T> _completer = Completer<T>();

  Future<T> get result => _completer.future;
  bool get isCompleted => _completer.isCompleted;

  void complete(T value) {
    if (!_completer.isCompleted) _completer.complete(value);
  }

  void completeError(Object error, StackTrace stackTrace) {
    if (!_completer.isCompleted) _completer.completeError(error, stackTrace);
  }
}
