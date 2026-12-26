import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_log.dart';
import 'network_route.dart';

/// 站点访问异常，message 可直接展示给用户。
class SiteException implements Exception {
  final String message;

  const SiteException(this.message);

  @override
  String toString() => message;
}

/// 站点 HTTP 返回非 200 时的用户文案。
String siteHttpErrorMessage(int statusCode, String path) {
  if (statusCode >= 500) {
    return '站点服务器暂时不可用（HTTP $statusCode），与本地网络或代理无关，请稍后重试。';
  }
  if (statusCode == 404) {
    return '页面不存在（HTTP 404，$path）。';
  }
  return '站点返回异常状态 HTTP $statusCode（$path），请稍后重试。';
}

/// 所有线路尝试都失败时的用户文案（纯函数，便于测试）。
String buildSiteConnectFailureMessage({
  required List<String> failures,
  required String? proxy,
}) {
  final detail = failures.join('；');
  final triedProxy = proxy != null && failures.length > 1;
  if (triedProxy) {
    return '网络连接失败：直连与代理（$proxy）均未能连通（$detail）。'
        '可能是站点服务器暂时不可用，或当前网络（含 TUN 全局代理）拦截了访问。'
        '请稍后重试，或在首页点「网络诊断」查看。';
  }
  return '网络连接失败：无法直连 ${SiteClient.hostLabel}（$detail）。'
      '当前未检测到可用代理：可能是站点服务器暂时不可用，也可能是站点线路故障。'
      '可到「设置与关于 → 网络与代理」运行诊断。';
}

/// 站点 HTTP 客户端（I10：代理兼容；I12：自动识别本机代理客户端）。
///
/// 站点只对国内 IP 开放，默认策略是「原站直连优先」：
/// 1. 优先直连原站点（`findProxy = DIRECT`），保持国内出口 IP；
/// 2. 直连遇到连接层失败时，若检测到 Windows 系统代理或正在运行的本机代理客户端
///    （SakuraCat / Clash 等，即使系统代理开关未开），自动改走该代理重试；
/// 3. 站点返回 HTTP 5xx 时不再回退（服务器已响应，属于站点故障）；
/// 4. 线路确定后更新 [SiteNetwork.activeProxy]，让海报与播放器（libmpv）跟随同一出口；
/// 5. 站点证书 CN 与访问 IP 不匹配 —— 仅对本客户端跳过证书校验；
/// 6. 纯 HTTP 拉 HTML，不启动浏览器内核，避免触发页面里的 disable-devtool 反调试。
class SiteClient {
  SiteClient({
    String? baseUrl,
    Future<String?> Function({bool force})? proxyDetector,
    SiteRouteMode Function()? routeMode,
    this.connectionTimeout = const Duration(seconds: 7),
    this.requestTimeout = const Duration(seconds: 12),
  }) : endpoint = baseUrl ?? SiteClient.baseUrl,
       _proxyDetector =
           proxyDetector ??
           (({bool force = false}) async =>
               (await ProxyAutoDetector.detect(force: force)).address),
       _routeMode = routeMode ?? (() => SiteRouteMode.auto);

  static const String baseUrl = 'https://103.51.147.112:51120';
  static const String hostLabel = '103.51.147.112:51120';
  static const String coverBaseUrl = 'https://vres.jzxjlj.com';
  static const String userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// `auto` 模式下：直连失败并回退系统代理成功后，5 分钟内优先走代理，
  /// 避免每次请求都先等直连超时。
  static const Duration proxyPreferTtl = Duration(minutes: 5);

  final String endpoint;
  final Future<String?> Function({bool force}) _proxyDetector;
  final SiteRouteMode Function() _routeMode;
  final Duration connectionTimeout;
  final Duration requestTimeout;

  final Map<String, HttpClient> _clients = {};
  final Map<String, _CacheEntry> _cache = {};
  DateTime? _preferProxyUntil;
  String? _lastProxy;
  bool _hadRequest = false;

  HttpClient _clientFor(String? proxy) {
    final key = proxy ?? '';
    return _clients.putIfAbsent(key, () {
      final client = HttpClient()
        ..connectionTimeout = connectionTimeout
        ..idleTimeout = const Duration(seconds: 20)
        ..badCertificateCallback = ((certificate, host, port) => true);
      client.findProxy = proxy == null
          ? ((uri) => 'DIRECT')
          : ((uri) => 'PROXY $proxy');
      return client;
    });
  }

  void _reconcileProxy(String? proxy) {
    if (_hadRequest && _lastProxy == proxy) return;
    _hadRequest = true;
    if (_lastProxy == proxy) return;
    _lastProxy = proxy;
    _preferProxyUntil = null;
    // 系统代理端口变了或已关闭：清空上一次的线路选择，等本次请求重新判定。
    if (SiteNetwork.activeProxy != null &&
        SiteNetwork.activeProxy != proxy) {
      SiteNetwork.setActiveProxy(null);
    }
  }

  void _rememberSuccess(
    SiteRouteMode mode,
    SiteRouteAttempt attempt,
    String? proxy,
  ) {
    if (mode == SiteRouteMode.auto) {
      _preferProxyUntil = attempt.viaProxy
          ? DateTime.now().add(proxyPreferTtl)
          : null;
    }
    final nextActive = attempt.viaProxy ? proxy : null;
    if (SiteNetwork.activeProxy != nextActive) {
      SiteNetwork.setActiveProxy(nextActive);
      AppLog.i(
        'net',
        '站点线路切换为：${nextActive == null ? '直连' : '系统代理（$nextActive）'}',
      );
    }
  }

  /// 以 GET 方式拉取 HTML（UTF-8 解码）。[path] 形如 `/channel/1.html`。
  Future<String> getHtml(
    String path, {
    Duration ttl = const Duration(minutes: 3),
    bool force = false,
  }) async {
    final uri = Uri.parse('$endpoint$path');
    final key = uri.toString();
    final cached = _cache[key];
    if (!force &&
        cached != null &&
        DateTime.now().difference(cached.time) < ttl) {
      return cached.body;
    }

    final mode = _routeMode();
    final proxy = await _proxyDetector(force: false);
    _reconcileProxy(proxy);
    final preferProxy =
        _preferProxyUntil != null && DateTime.now().isBefore(_preferProxyUntil!);
    final attempts = planSiteRouteAttempts(
      mode: mode,
      systemProxy: proxy,
      preferProxy: preferProxy,
    );

    final sw = Stopwatch()..start();
    final failures = <String>[];
    for (final attempt in attempts) {
      final outcome = await _getOnce(uri, attempt);
      if (outcome is _HttpOutcome) {
        if (outcome.statusCode == 200) {
          _rememberSuccess(mode, attempt, proxy);
          _cache[key] = _CacheEntry(outcome.body, DateTime.now());
          AppLog.i(
            'net',
            'GET $path -> 200（${attempt.label}，${outcome.elapsedMs}ms，'
            '${outcome.body.length} chars）',
          );
          return outcome.body;
        }
        AppLog.w(
          'net',
          'GET $path -> HTTP ${outcome.statusCode}'
          '（${attempt.label}，${outcome.elapsedMs}ms）',
        );
        throw SiteException(siteHttpErrorMessage(outcome.statusCode, path));
      }
      final err = outcome as _ErrorOutcome;
      failures.add('${attempt.label}：${err.detail}');
      AppLog.w(
        'net',
        'GET $path · ${attempt.label} 失败（${outcome.elapsedMs}ms）：${err.detail}',
      );
    }

    final message = buildSiteConnectFailureMessage(
      failures: failures,
      proxy: proxy,
    );
    AppLog.w(
      'net',
      'GET $path 全部线路不可用（${sw.elapsedMilliseconds}ms）：${failures.join(' | ')}',
    );
    throw SiteException(message);
  }

  Future<_AttemptOutcome> _getOnce(Uri uri, SiteRouteAttempt attempt) async {
    final sw = Stopwatch()..start();
    final client = _clientFor(attempt.proxy);
    try {
      final request = await client.getUrl(uri).timeout(requestTimeout);
      request.headers.set('User-Agent', userAgent);
      request.headers.set(
        'Accept',
        'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      );
      request.headers.set('Accept-Language', 'zh-CN,zh;q=0.9');
      final response = await request.close().timeout(requestTimeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(requestTimeout);
      return _HttpOutcome(
        statusCode: response.statusCode,
        body: body,
        elapsedMs: sw.elapsedMilliseconds,
      );
    } on TimeoutException {
      return _ErrorOutcome(
        kind: _FailKind.timeout,
        detail: '${requestTimeout.inSeconds} 秒内无响应',
        elapsedMs: sw.elapsedMilliseconds,
      );
    } on SocketException catch (e) {
      final timedOut = e.message.toLowerCase().contains('timed out');
      return _ErrorOutcome(
        kind: _FailKind.socket,
        detail: timedOut
            ? '连接超时（${connectionTimeout.inSeconds} 秒）'
            : (e.message.isNotEmpty
                  ? e.message
                  : (e.osError?.message ?? '连接失败')),
        elapsedMs: sw.elapsedMilliseconds,
      );
    } on HandshakeException catch (e) {
      return _ErrorOutcome(
        kind: _FailKind.handshake,
        detail: 'HTTPS 握手失败：${e.message}',
        elapsedMs: sw.elapsedMilliseconds,
      );
    } catch (e) {
      return _ErrorOutcome(
        kind: _FailKind.other,
        detail: '$e',
        elapsedMs: sw.elapsedMilliseconds,
      );
    }
  }

  void close() {
    for (final client in _clients.values) {
      client.close(force: true);
    }
    _clients.clear();
  }
}

enum _FailKind { timeout, socket, handshake, other }

sealed class _AttemptOutcome {
  const _AttemptOutcome(this.elapsedMs);
  final int elapsedMs;
}

class _HttpOutcome extends _AttemptOutcome {
  const _HttpOutcome({
    required this.statusCode,
    required this.body,
    required int elapsedMs,
  }) : super(elapsedMs);

  final int statusCode;
  final String body;
}

class _ErrorOutcome extends _AttemptOutcome {
  const _ErrorOutcome({
    required this.kind,
    required this.detail,
    required int elapsedMs,
  }) : super(elapsedMs);

  final _FailKind kind;
  final String detail;
}

class _CacheEntry {
  final String body;
  final DateTime time;

  _CacheEntry(this.body, this.time);
}