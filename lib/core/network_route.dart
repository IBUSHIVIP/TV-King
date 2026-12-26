import 'dart:async';
import 'dart:convert';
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

/// 代理来源：Windows 系统代理，或自动识别到的本机代理客户端。
enum ProxySource { system, localApp }

/// 一次代理自动识别的结果（I12）。
class ProxyDetection {
  const ProxyDetection({this.address, this.source, this.clientName});

  const ProxyDetection.none()
    : address = null,
      source = null,
      clientName = null;

  /// 可用的 `host:port`；null 表示未检测到。
  final String? address;
  final ProxySource? source;

  /// 本机代理客户端名称（如 `SakuraCat` / `Clash / Mihomo`）。
  final String? clientName;

  bool get hasProxy => address != null;
  bool get isLocalApp => source == ProxySource.localApp;

  /// 面向用户的线路名称。
  String get routeLabel {
    if (address == null) return '未检测到代理';
    if (isLocalApp) {
      final name = clientName?.trim() ?? '';
      return name.isEmpty ? '本机代理' : '本机代理（$name）';
    }
    return '系统代理';
  }

  String get displayText =>
      address == null ? '未检测到代理' : '$routeLabel $address';
}

/// 本机代理客户端在回环地址上的监听端口。
class LocalProxyPort {
  const LocalProxyPort({
    required this.host,
    required this.port,
    required this.pid,
  });

  final String host;
  final int port;
  final int pid;

  String get address => host.contains(':') ? '[$host]:$port' : '$host:$port';
}

/// 解析 `netstat -ano -p tcp` 输出中的 LISTENING 端口。
///
/// 只保留本机回环 / 通配地址（127.0.0.1、0.0.0.0、[::1]、[::]）。
List<LocalProxyPort> parseNetstatListeners(String output) {
  final result = <LocalProxyPort>[];
  for (final raw in const LineSplitter().convert(output)) {
    final line = raw.trim();
    if (!line.startsWith('TCP')) continue;
    final parts = line.split(RegExp(r'\s+'));
    if (parts.length < 5) continue;
    final state = parts[3].toUpperCase();
    if (state != 'LISTENING' && parts[3] != '侦听') continue;
    final pid = int.tryParse(parts[4]);
    if (pid == null) continue;
    final local = parts[1];
    final colon = local.lastIndexOf(':');
    if (colon <= 0) continue;
    final port = int.tryParse(local.substring(colon + 1));
    if (port == null || port <= 0) continue;
    final hostRaw = local.substring(0, colon);
    final String host;
    if (hostRaw == '127.0.0.1') {
      host = '127.0.0.1';
    } else if (hostRaw == '0.0.0.0') {
      host = '127.0.0.1';
    } else if (hostRaw == '[::1]') {
      host = '::1';
    } else if (hostRaw == '[::]') {
      host = '127.0.0.1';
    } else {
      continue;
    }
    result.add(LocalProxyPort(host: host, port: port, pid: pid));
  }
  return result;
}

/// 解析 `tasklist /fo csv /nh` 输出：`"core.exe","9768",...` → {pid: 进程名}。
Map<int, String> parseTaskListCsv(String output) {
  final result = <int, String>{};
  final re = RegExp(r'^"([^"]*)","(\d+)"');
  for (final raw in const LineSplitter().convert(output)) {
    final m = re.firstMatch(raw.trim());
    if (m == null) continue;
    final pid = int.tryParse(m.group(2)!);
    if (pid != null) result[pid] = m.group(1)!;
  }
  return result;
}

/// 已知代理客户端进程名 → 展示名称；无法识别的进程返回 null。
///
/// `core.exe` 是多个客户端（SakuraCat / Clash Verge 等）共用的内核名，
/// 这里返回空串表示「通用代理内核」，由调用方结合同一快照中的客户端名补全。
String? proxyClientNameFor(String imageName) {
  final n = imageName.trim().toLowerCase();
  if (n.isEmpty) return null;
  if (n.contains('sakuracat')) return 'SakuraCat';
  if (n.contains('clash') || n.contains('mihomo')) return 'Clash / Mihomo';
  if (n.contains('v2ray') || n.contains('xray')) return 'v2rayN / Xray';
  if (n.contains('sing-box') || n.contains('singbox')) return 'sing-box';
  if (n.contains('flclash')) return 'FlClash';
  if (n.contains('nekoray')) return 'NekoRay';
  if (n.contains('shadowsocks') || n.contains('ssr')) return 'Shadowsocks';
  if (n.contains('hiddify')) return 'Hiddify';
  if (n.contains('karing')) return 'Karing';
  if (n == 'core.exe') return '';
  return null;
}

/// 本机代理候选端口。
class LocalProxyCandidate {
  const LocalProxyCandidate({
    required this.address,
    required this.port,
    required this.clientName,
  });

  final String address;
  final int port;
  final String clientName;
}

/// 从 netstat/tasklist 快照中筛选代理进程的监听端口，并按常用代理端口排序。
List<LocalProxyCandidate> planLocalProxyCandidates({
  required String netstatOutput,
  required String taskListOutput,
}) {
  const preferredPorts = [
    7890,
    7897,
    12450,
    7891,
    1080,
    10809,
    10808,
    2080,
    20171,
    1082,
    7892,
    2334,
  ];
  final procs = parseTaskListCsv(taskListOutput);
  final matchedPids = <int>{};
  String? knownName;
  for (final entry in procs.entries) {
    final name = proxyClientNameFor(entry.value);
    if (name == null) continue;
    matchedPids.add(entry.key);
    if (name.isNotEmpty) {
      if (knownName == null || name == 'SakuraCat') knownName = name;
    }
  }
  final candidates = <LocalProxyCandidate>[];
  final seen = <String>{};
  for (final port in parseNetstatListeners(netstatOutput)) {
    if (!matchedPids.contains(port.pid)) continue;
    if (!seen.add(port.address)) continue;
    candidates.add(
      LocalProxyCandidate(
        address: port.address,
        port: port.port,
        clientName: knownName ?? '本地代理',
      ),
    );
  }
  int rank(LocalProxyCandidate c) {
    final idx = preferredPorts.indexOf(c.port);
    return idx >= 0 ? idx : preferredPorts.length + c.port;
  }

  candidates.sort((a, b) => rank(a).compareTo(rank(b)));
  return candidates;
}

/// 验证某个 `host:port` 确实是可用的 HTTP 代理（通过它访问一次国内 HTTP 探测页）。
Future<bool> verifyLocalHttpProxy(
  String address, {
  Duration timeout = const Duration(milliseconds: 1800),
}) async {
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..findProxy = ((uri) => 'PROXY $address')
    ..badCertificateCallback = ((certificate, host, port) => true);
  try {
    final req = await client
        .getUrl(Uri.parse('http://www.baidu.com/'))
        .timeout(timeout);
    req.headers.set(
      'User-Agent',
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    );
    req.headers.set('Connection', 'close');
    final resp = await req.close().timeout(timeout);
    await resp.drain<void>().timeout(timeout);
    return resp.statusCode >= 200 && resp.statusCode < 400;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

/// 代理自动识别（I12）：
/// 1. 优先读取 Windows 系统代理（`ProxyEnable=1`）；
/// 2. 系统代理开关未开启时，识别正在运行的本机代理客户端（SakuraCat / Clash 等）
///    的回环监听端口，并验证其中一个确实是可用的 HTTP 代理端口；
/// 3. 结果短缓存 5 秒；设置页 / 网络诊断使用 `force: true` 读取最新值。
class ProxyAutoDetector {
  ProxyAutoDetector._();

  static const Duration _cacheTtl = Duration(seconds: 5);
  static ProxyDetection _cached = const ProxyDetection.none();
  static DateTime _cachedAt = DateTime.fromMillisecondsSinceEpoch(0);
  static String? _lastLoggedKey;

  static Future<ProxyDetection> detect({bool force = false}) async {
    final now = DateTime.now();
    if (!force && now.difference(_cachedAt) < _cacheTtl) return _cached;

    ProxyDetection result;
    final system = await SystemProxyDetector.detect(force: force);
    if (system != null) {
      result = ProxyDetection(
        address: system,
        source: ProxySource.system,
      );
    } else if (!Platform.isWindows) {
      result = const ProxyDetection.none();
    } else {
      result = await _detectLocalApp();
    }

    _cached = result;
    _cachedAt = DateTime.now();
    final key =
        '${result.source?.name}:${result.address}:${result.clientName ?? ''}';
    if (key != _lastLoggedKey) {
      _lastLoggedKey = key;
      AppLog.i('net', '代理自动识别：${result.displayText}');
    }
    return result;
  }

  static Future<ProxyDetection> _detectLocalApp() async {
    try {
      final outputs = await Future.wait([
        Process.run('netstat', ['-ano', '-p', 'tcp']),
        Process.run('tasklist', ['/fo', 'csv', '/nh']),
      ]);
      return await detectFromSnapshot(
        netstatOutput: '${outputs[0].stdout}',
        taskListOutput: '${outputs[1].stdout}',
        verify: verifyLocalHttpProxy,
      );
    } catch (e) {
      AppLog.w('net', '自动识别本机代理客户端失败: $e');
      return const ProxyDetection.none();
    }
  }

  /// 从命令输出快照计算本机代理（纯解析 + 可注入 verify，便于单测）。
  static Future<ProxyDetection> detectFromSnapshot({
    required String netstatOutput,
    required String taskListOutput,
    required Future<bool> Function(String address) verify,
  }) async {
    final candidates = planLocalProxyCandidates(
      netstatOutput: netstatOutput,
      taskListOutput: taskListOutput,
    );
    for (final candidate in candidates) {
      if (await verify(candidate.address)) {
        return ProxyDetection(
          address: candidate.address,
          source: ProxySource.localApp,
          clientName: candidate.clientName,
        );
      }
    }
    return const ProxyDetection.none();
  }

  static void invalidate() {
    _cachedAt = DateTime.fromMillisecondsSinceEpoch(0);
    SystemProxyDetector.invalidate();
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