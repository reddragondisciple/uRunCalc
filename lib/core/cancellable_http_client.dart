import 'dart:async';

import 'package:http/http.dart' as http;

/// HTTP-клиент, у которого можно прервать текущие запросы.
///
/// Провайдеры держат один и тот же объект, поэтому смена трека закрывает
/// незавершённые Overpass, погодные и COG-запросы, не дожидаясь их ответа.
/// Следующий расчёт идёт через новый внутренний клиент — провайдеры при этом
/// пересоздавать не нужно.
class CancellableHttpClient extends http.BaseClient {
  CancellableHttpClient({http.Client Function()? createClient})
    : _createClient = createClient ?? (() => http.Client());

  final http.Client Function() _createClient;
  late http.Client _inner = _createClient();
  int _generation = 0;
  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) {
      throw http.ClientException('HTTP-клиент закрыт');
    }
    final generation = _generation;
    final response = await _inner.send(request);
    if (generation != _generation) {
      // Ответ пришёл уже после отмены: закрываем поток, чтобы тело не
      // дочитывалось в память.
      unawaited(response.stream.listen(null).cancel());
      throw http.ClientException('Запрос отменён');
    }
    return response;
  }

  /// Прерывает текущие запросы. Следующие пойдут через новый клиент.
  void cancelPending() {
    if (_closed) return;
    _generation++;
    final previous = _inner;
    _inner = _createClient();
    previous.close();
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _inner.close();
  }
}
