import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../core/config/app_config.dart';

/// 远程校区数据请求结果：304 或 200 正文（可能带 ETag）。
sealed class CampusFetchResult {
  const CampusFetchResult();
}

final class CampusFetchNotModified extends CampusFetchResult {
  const CampusFetchNotModified();
}

final class CampusFetchUpdated extends CampusFetchResult {
  const CampusFetchUpdated({required this.body, this.etag});

  final String body;
  final String? etag;
}

/// 远程校区数据源（测试可注入假实现）。
abstract interface class CampusRemoteFetcher {
  Future<CampusFetchResult> fetch({String? etag});
}

/// 从 GitHub raw 拉 `campuses.json`，带 ETag 条件请求与总超时。
///
/// 只发 GET，不带任何设备 / 用户信息；失败抛异常，由上层静默回退本地数据。
class HttpCampusRemoteFetcher implements CampusRemoteFetcher {
  const HttpCampusRemoteFetcher({
    this.url = AppConfig.campusDataUrl,
    this.timeout = AppConfig.campusDataTimeout,
    this.userAgent = AppConfig.userAgentPackageName,
  });

  final String url;
  final Duration timeout;
  final String userAgent;

  @override
  Future<CampusFetchResult> fetch({String? etag}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      return await _request(client, etag).timeout(timeout);
    } finally {
      client.close(force: true);
    }
  }

  Future<CampusFetchResult> _request(HttpClient client, String? etag) async {
    final request = await client.getUrl(Uri.parse(url));
    request.headers.set(HttpHeaders.userAgentHeader, userAgent);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (etag != null && etag.isNotEmpty) {
      request.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
    }
    final response = await request.close();
    if (response.statusCode == HttpStatus.notModified) {
      await response.drain<void>();
      return const CampusFetchNotModified();
    }
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException('远程校区数据返回 HTTP ${response.statusCode}');
    }
    final body = await _readBody(response);
    return CampusFetchUpdated(
      body: body,
      etag: response.headers.value(HttpHeaders.etagHeader),
    );
  }

  Future<String> _readBody(HttpClientResponse response) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      bytes.add(chunk);
      if (bytes.length > AppConfig.campusDataMaxBytes) {
        throw const FormatException('远程校区数据过大');
      }
    }
    return utf8.decode(bytes.takeBytes());
  }
}
