import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Имитация S3/HTTP-сервера с поддержкой Range для COG.
class RangeServer {
  RangeServer(
    this.bytes, {
    this.status = 200,
    this.contentLength = true,
    this.rangeStatus = 206,
    this.probeStatus = 206,
  });

  final Uint8List bytes;
  final int status;
  final bool contentLength;
  final int rangeStatus;
  final int probeStatus;
  final List<http.Request> requests = <http.Request>[];

  http.Client get client => MockClient((request) async {
    requests.add(request);
    if (status != 200) {
      return http.Response('', status);
    }
    if (request.method == 'HEAD') {
      return http.Response(
        '',
        200,
        headers: contentLength
            ? <String, String>{'content-length': '${bytes.length}'}
            : const <String, String>{},
      );
    }

    final range = request.headers['range'] ?? request.headers['Range'];
    final match = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range ?? '');
    if (match == null) {
      return http.Response.bytes(bytes, 200);
    }
    if (rangeStatus != 206) {
      return http.Response.bytes(bytes, rangeStatus);
    }

    final start = int.parse(match.group(1)!);
    final requestedEnd = int.parse(match.group(2)!);
    if (start == 0 && requestedEnd == 0 && probeStatus != 206) {
      return http.Response('', probeStatus);
    }
    if (start >= bytes.length) {
      return http.Response.bytes(
        Uint8List(0),
        206,
        headers: <String, String>{'content-range': 'bytes */${bytes.length}'},
      );
    }
    final end = requestedEnd.clamp(start, bytes.length - 1);
    final body = bytes.sublist(start, end + 1);
    return http.Response.bytes(
      body,
      206,
      headers: <String, String>{
        'content-range': 'bytes $start-$end/${bytes.length}',
      },
    );
  });
}
