import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'app_log.dart';

/// 站点访问异常，message 可直接展示给用户。
class SiteException implements Exception {
  final String message;

  const SiteException(this.message);

  @override
  String toString() => message;
}

/// 站点 HTTP 客户端。
///
/// 硬约束（见《Flutter-迭代开发计划.md》）：
/// 1. 站点只对国内 IP 开放 —— 显式 `findProxy = DIRECT`，绝不走系统代理/VPN；
/// 2. 站点证书 CN 与访问 IP 不匹配 —— 仅对本客户端跳过证书校验；
/// 3. 纯 HTTP 拉 HTML，不启动浏览器内核，避免触发页面里的 disable-devtool 反调试。
class SiteClient {
  SiteClient();

  static const String baseUrl = 'https://103.51.147.112:51120';
  static const String coverBaseUrl = 'https://vres.jzxjlj.com';
  static const String userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  late final HttpClient _raw = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 20)
    ..badCertificateCallback = ((certificate, host, port) => true)
    ..findProxy = ((uri) => 'DIRECT');

  late final http.Client _http = IOClient(_raw);

  final Map<String, _CacheEntry> _cache = {};

  /// 以 GET 方式拉取 HTML（UTF-8 解码）。[path] 形如 `/channel/1.html`。
  Future<String> getHtml(
    String path, {
    Duration ttl = const Duration(minutes: 3),
    bool force = false,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final key = uri.toString();
    final cached = _cache[key];
    if (!force &&
        cached != null &&
        DateTime.now().difference(cached.time) < ttl) {
      return cached.body;
    }

    final sw = Stopwatch()..start();
    try {
      final response = await _http.get(
        uri,
        headers: const {
          'User-Agent': userAgent,
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9',
        },
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        AppLog.w(
          'net',
          'GET $path -> HTTP ${response.statusCode} (${sw.elapsedMilliseconds}ms)',
        );
        throw SiteException('服务器返回 ${response.statusCode}（$path）');
      }
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      _cache[key] = _CacheEntry(body, DateTime.now());
      AppLog.i(
        'net',
        'GET $path -> 200 (${sw.elapsedMilliseconds}ms, ${body.length} chars)',
      );
      return body;
    } on SiteException {
      rethrow;
    } on TimeoutException {
      AppLog.w('net', 'GET $path 超时 (${sw.elapsedMilliseconds}ms)');
      throw const SiteException('请求超时。请检查网络，并确认未开启代理/VPN（站点仅限国内 IP 直连）。');
    } on SocketException catch (e) {
      AppLog.w('net', 'GET $path 连接失败: ${e.message}');
      throw SiteException('网络连接失败：${e.message}。请确认未开启代理/VPN，且当前为国内网络。');
    } on HandshakeException catch (e) {
      AppLog.w('net', 'GET $path 握手失败: ${e.message}');
      throw SiteException('HTTPS 握手失败：${e.message}');
    } on http.ClientException catch (e) {
      AppLog.w('net', 'GET $path 请求失败: ${e.message}');
      throw SiteException('网络请求失败：${e.message}');
    }
  }
}

class _CacheEntry {
  final String body;
  final DateTime time;

  _CacheEntry(this.body, this.time);
}