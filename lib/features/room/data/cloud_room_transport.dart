import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../core/config/app_config.dart';

class CloudRoomResponse {
  const CloudRoomResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// 轻云房间 HTTP 传输层（方便单测替换，不引入第三方 HTTP 库）。
abstract interface class CloudRoomTransport {
  Future<CloudRoomResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  });
}

class IoCloudRoomTransport implements CloudRoomTransport {
  const IoCloudRoomTransport({this.timeout = AppConfig.cloudRoomTimeout});

  final Duration timeout;

  @override
  Future<CloudRoomResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.openUrl(method, uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      headers.forEach(request.headers.set);
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(body);
      }
      final response = await request.close().timeout(timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      return CloudRoomResponse(statusCode: response.statusCode, body: text);
    } finally {
      client.close(force: true);
    }
  }
}
