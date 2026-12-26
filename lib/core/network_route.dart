import 'dart:async';
import 'dart:io';

import 'app_log.dart';

/// 站点业务流量的线路模式（I10）。
///
/// 站点只对国内 IP 开放，所以默认优先直连（不读系统代理）；
/// 但有些用户开着代理（系统代理 / TUN 全局），直连可能被接管或不可达，
/// 因此提供自动回退到系统代理的能力。
enum SiteRouteMode {
  /// 智能（默认）：优先直连，连接失败且系统代理存在时自动改走系统代理。
  auto,

  /// 始终直连（绕过系统代理）。
  direct,

  /// 优先走系统代理，失败回退直连（适合代理客户端已配置国内出口/规则的情况）。
  systemProxy,
}

extension SiteRouteModeLabels on SiteRouteMode {
  String get label => switch (this) {
    SiteRouteMode.auto => '智能（推荐）',
    SiteRouteMode.direct => '始终直连',
    SiteRouteMode.systemProxy => '系统代理优先',
  };

  String get description => switch (this) {
    SiteRouteMode.auto => '优先直连，直连失败时自动尝试系统代理',
    SiteRouteMode.direct => '始终直连，不读取系统代理',
    SiteRouteMode.systemProxy => '优先走系统代理，失败再回退直连',
  };

  /// 解析持久化的字符串；非法值回退到智能模式。
  static SiteRouteMode parse(String? raw) {
    return switch (raw) {
      'direct' => SiteRouteMode.direct,
      'systemProxy' => SiteRouteMode.systemProxy,
      _ => SiteRouteMode.auto,
    };
  }
}

/// 把 Windows 注册表 / 配置里的代理串规范化为 `host:port`。
///
/// 支持：
/// - `http://127.0.0.1:12450` → `127.0.0.1:12450`
/// - `http=127.0.0.1:7890;https=127.0.0.1:7890` → `127.0.0.1:7890`
/// - `127.0.0.1:12450/` → `127.0.0.1:12450`
/// - 带凭据的 `user:pass@host:port` 只保留 `host:port`（Dart 的 PROXY 不支持内嵌认证）
String? normalizeSystemProxy(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return null;
  if (value.contains('=')) {
    String? picked;
    for (final part in value.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final scheme = part.substring(0, idx).trim().toLowerCase();
      final addr = part.substring(idx + 1).trim();
      if (addr.isEmpty) continue;
      if (scheme == 'https') {
        picked = addr;
        break;
      }
      if (scheme == 'http') picked ??= addr;
    }
    value = picked ?? '';
  }
  value = value.replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://'), '').trim();
  // 去掉尾部路径（部分代理配置形如 127.0.0.1:12450/）
  final slash = value.indexOf('/');
  if (slash >= 0) value = value.substring(0, slash);
  // 去掉内嵌凭据，只保留 host:port
  final at = value.lastIndexOf('@');
  if (at >= 0) value = value.substring(at + 1);
  value = value.trim();
  return value.isEmpty ? null : value;
}

/// Windows 系统代理（Internet Settings）检测。
///
/// 带短缓存，避免每次请求都启动 `reg query`；设置页 / 网络诊断使用 `force: true`
/// 读取最新值。非 Windows 或未开启返回 null。
class SystemProxyDetector {
  SystemProxyDetector._();

  static const Duration _cacheTtl = Duration(seconds: 5);
  static String? _cached;
  static DateTime _cachedAt = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<String?> detect({bool force = false}) async {
    if (!Platform.isWindows) return null;
    final now = DateTime.now();
    if (!force && now.difference(_cachedAt) < _cacheTtl) return _cached;
    String? result;
    try {
      final enable = await Process.run('reg', [
        'query',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        '/v',
        'ProxyEnable',
      ]);
      final enableOut = '${enable.stdout}';
      if (RegExp(
        r'ProxyEnable\s+REG_DWORD\s+0x0*1',
        caseSensitive: false,
      ).hasMatch(enableOut)) {
        final server = await Process.run('reg', [
          'query',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
          '/v',
          'ProxyServer',
        ]);
        final serverOut = '${server.stdout}';
        final m = RegExp(r'ProxyServer\s+REG_SZ\s+(.+)').firstMatch(serverOut);
        result = normalizeSystemProxy(m?.group(1) ?? '');
      }
    } catch (e) {
      AppLog.w('net', '读取系统代理设置失败: $e');
      result = null;
    }
    _cached = result;
    _cachedAt = DateTime.now();
    return result;
  }

  static void invalidate() {
    _cachedAt = DateTime.fromMillisecondsSinceEpoch(0);
  }
}

/// 站点业务链路当前实际使用的出口（由 [SiteClient] 在每次请求成功后更新）。
///
/// 供全局海报 `HttpOverrides` 与播放器（libmpv `http-proxy`）跟随：
/// - `null`：直连（`DIRECT`）
/// - `host:port`：系统代理
class SiteNetwork {
  SiteNetwork._();

  static String? activeProxy;

  static bool get usingProxy => activeProxy != null;

  static String? get activeProxyUrl =>
      activeProxy == null ? null : 'http://$activeProxy';

  static String findProxyFor(Uri uri) {
    final proxy = activeProxy;
    return proxy == null ? 'DIRECT' : 'PROXY $proxy';
  }

  static void setActiveProxy(String? proxy) {
    activeProxy = proxy;
  }
}

/// 单次请求的线路选择：直连或经某个系统代理。
class SiteRouteAttempt {
  const SiteRouteAttempt._(this.proxy);

  const SiteRouteAttempt.direct() : this._(null);
  const SiteRouteAttempt.proxy(String proxy) : this._(proxy);

  /// null 表示直连；非空为 `host:port`。
  final String? proxy;

  bool get viaProxy => proxy != null;

  String get label => proxy == null ? '直连' : '系统代理（$proxy）';
}

/// 按当前模式、系统代理与自动偏好生成尝试顺序（纯函数，便于测试）。
List<SiteRouteAttempt> planSiteRouteAttempts({
  required SiteRouteMode mode,
  required String? systemProxy,
  required bool preferProxy,
}) {
  const direct = SiteRouteAttempt.direct();
  if (systemProxy == null || mode == SiteRouteMode.direct) {
    return const [direct];
  }
  final proxy = SiteRouteAttempt.proxy(systemProxy);
  if (mode == SiteRouteMode.systemProxy) return [proxy, direct];
  return preferProxy ? [proxy, direct] : [direct, proxy];
}