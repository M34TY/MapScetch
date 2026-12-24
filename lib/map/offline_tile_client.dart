import 'dart:async';

import 'package:http/http.dart' as http;

/// Serves expired cached tiles when there is no network.
///
/// flutter_map revalidates an expired cached tile with a conditional request
/// (If-None-Match / If-Modified-Since) and fails if the network is down. Such a
/// request proves a cached copy exists, so on a connection failure we answer
/// "304 Not Modified" and flutter_map shows that copy. The validators are
/// echoed so the tile can still be revalidated later; the short max-age makes
/// that happen soon after the connection is back.
class OfflineTileClient extends http.BaseClient {
  OfflineTileClient(this._inner, {this.timeout = const Duration(seconds: 15)});
  final http.Client _inner;
  final Duration timeout;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    try {
      return await _inner.send(request).timeout(timeout);
    } on http.RequestAbortedException {
      rethrow; // tile scrolled out of view
    } catch (_) {
      final etag = request.headers['if-none-match'];
      final modified = request.headers['if-modified-since'];
      if (etag == null && modified == null) rethrow;
      return http.StreamedResponse(const Stream.empty(), 304, request: request, headers: {
        'cache-control': 'max-age=300',
        'age': '0',
        'etag': ?etag,
        'last-modified': ?modified,
      });
    }
  }

  @override
  void close() => _inner.close();
}
