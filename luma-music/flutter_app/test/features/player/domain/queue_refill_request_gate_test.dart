import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/features/player/domain/queue_refill_request_gate.dart';

void main() {
  test(
    'repeated requests share a result and keep the newest revision',
    () async {
      final gate = QueueRefillRequestGate<List<String>>();

      final firstResult = gate.defer(3);
      final repeatedResult = gate.defer(4);

      expect(identical(firstResult, repeatedResult), isTrue);
      final request = gate.take();
      expect(request?.revision, 4);
      request!.complete(['track-a']);
      expect(await firstResult, ['track-a']);
    },
  );

  test('taking a request allows a separate later request', () async {
    final gate = QueueRefillRequestGate<int>();

    final firstResult = gate.defer(1);
    final first = gate.take()!;
    final secondResult = gate.defer(2);
    final second = gate.take()!;

    expect(identical(firstResult, secondResult), isFalse);
    first.complete(10);
    second.complete(20);
    expect(await firstResult, 10);
    expect(await secondResult, 20);
  });

  test('cancel completes a pending request with its fallback value', () async {
    final gate = QueueRefillRequestGate<List<String>>();
    final result = gate.defer(8);

    gate.cancel(const <String>[]);

    expect(await result, isEmpty);
    expect(gate.take(), isNull);
  });
}
