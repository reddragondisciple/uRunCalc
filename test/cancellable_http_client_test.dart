import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ultra_run_calc/core/cancellable_http_client.dart';

class _RecordingClient extends http.BaseClient {
  _RecordingClient({this.gate});

  final Completer<http.StreamedResponse>? gate;
  int sends = 0;
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    sends++;
    final pending = gate;
    if (pending != null) return pending.future;
    return Future<http.StreamedResponse>.value(
      http.StreamedResponse(Stream<List<int>>.empty(), 200),
    );
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  test('requests go through the current inner client', () async {
    final first = _RecordingClient();
    final second = _RecordingClient();
    final queue = <_RecordingClient>[first, second];
    final client = CancellableHttpClient(createClient: () => queue.removeAt(0));

    final response = await client.get(Uri.parse('https://example.com/a'));

    expect(response.statusCode, 200);
    expect(first.sends, 1);
    expect(first.closed, isFalse);

    client.cancelPending();
    expect(first.closed, isTrue);

    await client.get(Uri.parse('https://example.com/b'));
    expect(second.sends, 1);
    client.close();
    expect(second.closed, isTrue);
  });

  test('pending request is aborted and fails', () async {
    final gate = Completer<http.StreamedResponse>();
    final first = _RecordingClient(gate: gate);
    final second = _RecordingClient();
    final queue = <_RecordingClient>[first, second];
    final client = CancellableHttpClient(createClient: () => queue.removeAt(0));

    final pending = client.get(Uri.parse('https://example.com/slow'));
    client.cancelPending();
    gate.complete(
      http.StreamedResponse(Stream<List<int>>.fromIterable(<List<int>>[]), 200),
    );

    await expectLater(pending, throwsA(isA<http.ClientException>()));
    expect(first.closed, isTrue);

    final next = await client.get(Uri.parse('https://example.com/next'));
    expect(next.statusCode, 200);
    expect(second.sends, 1);
  });

  test('closed client rejects new requests', () async {
    final inner = _RecordingClient();
    final client = CancellableHttpClient(createClient: () => inner);
    client.close();

    await expectLater(
      client.get(Uri.parse('https://example.com')),
      throwsA(isA<http.ClientException>()),
    );
    expect(inner.sends, 0);
    // Повторное закрытие безопасно.
    client.close();
  });
}
