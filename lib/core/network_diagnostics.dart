import 'dart:async';
import 'dart:io';

import 'network_check.dart';
import 'network_route.dart';
import 'site_client.dart';

/// 单条站点探测结果（直连或经系统代理）。
class SiteProbeResult {
  const SiteProbeResult({
    required this.viaProxy,
    required this.statusCode,
    required this.elapsedMs,
    required this.detail,
    this.proxyLabel,
  });

  final bool viaProxy;

  /// 收到 HTTP 响应时非空；连接失败 / 超时为空。
  final int? statusCode;
  final int elapsedMs;

  /// 失败原因；成功时为空字符串。
  final String detail;

  /// 代理线路展示名（如「系统代理」/「本机代理」）；为空回退到「系统代理」。
  final String? proxyLabel;

  bool get reachable => statusCode != null;
  bool get ok => statusCode == 200;
  String get routeLabel => viaProxy ? (proxyLabel ?? '系统代理') : '直连';

  String get summary {
    if (statusCode != null) return 'HTTP $statusCode · $elapsedMs ms';
    return detail;
  }
}

/// 一次完整网络诊断的结果。
class NetworkReport {
  const NetworkReport({
    required this.proxy,
    required this.directEgress,
    required this.proxyEgress,
    required this.siteDirect,
    required this.siteProxy,
    this.proxySource,
    this.proxyClientName,
  });

  /// 诊断时识别到的代理（`host:port`）；未检测到为 null。
  final String? proxy;
  final EgressInfo directEgress;
  final EgressInfo? proxyEgress;
  final SiteProbeResult siteDirect;
  final SiteProbeResult? siteProxy;

  /// 代理来源：系统代理 / 本机代理客户端；旧测试不传时按系统代理展示。
  final ProxySource? proxySource;
  final String? proxyClientName;

  bool get isLocalProxy => proxySource == ProxySource.localApp;

  String get proxyRouteLabel {
    if (proxy == null) return '未检测到代理';
    if (isLocalProxy) {
      final name = proxyClientName?.trim() ?? '';
      return name.isEmpty ? '本机代理' : '本机代理（$name）';
    }
    return '系统代理';
  }
}

/// 诊断结论；[level]：0 正常 / 1 可恢复提示 / 2 异常。
class NetworkVerdict {
  const NetworkVerdict({
    required this.title,
    required this.detail,
    required this.level,
  });

  final String title;
  final String detail;
  final int level;
}

String _probeFailText(SiteProbeResult r) {
  if (r.statusCode != null) return '返回 HTTP ${r.statusCode}';
  return r.detail;
}

/// 根据诊断结果给出结论与下一步建议（纯函数，便于测试）。
NetworkVerdict evaluateNetworkReport(NetworkReport r) {
  final d = r.siteDirect;
  final p = r.siteProxy;

  if (d.ok) {
    return NetworkVerdict(
      title: '站点直连正常',
      detail: '站点接口响应正常（${d.summary}）。若播放仍失败，通常是片源线路问题，可在详情页切换线路。',
      level: 0,
    );
  }

  if (p != null && p.ok) {
    final local = r.isLocalProxy;
    final proxyName = local ? '本机代理' : '系统代理';
    final clientName = r.proxyClientName?.trim() ?? '';
    final clientNote = local && clientName.isNotEmpty ? '（$clientName）' : '';
    return NetworkVerdict(
      title: '站点可经$proxyName访问',
      detail:
          '直连${_probeFailText(d)}，但经$proxyName$clientNote（${r.proxy}）可访问站点（${p.summary}）。'
          '智能模式会自动改走$proxyName，海报与播放器也会跟随同一线路。'
          '如果仍无法播放，请检查代理出口是否为国内 IP。',
      level: 1,
    );
  }

  final probes = [d, ?p];
  final serverErrors = probes
      .where((e) => e.statusCode != null && e.statusCode! >= 500)
      .toList();
  if (serverErrors.isNotEmpty) {
    final codes = serverErrors
        .map((e) => '${e.routeLabel} HTTP ${e.statusCode}')
        .join('、');
    return NetworkVerdict(
      title: '站点服务器暂时不可用',
      detail:
          '$codes：服务器已经响应，但上游服务异常。这是站点侧故障，和本地代理开关无关，'
          '请稍后点「重新诊断」再试。',
      level: 2,
    );
  }

  final denied = probes
      .where((e) => e.statusCode == 401 || e.statusCode == 403)
      .toList();
  if (denied.isNotEmpty) {
    return NetworkVerdict(
      title: '站点拒绝访问',
      detail:
          '${denied.map((e) => '${e.routeLabel} HTTP ${e.statusCode}').join('、')}：'
          '可能是当前出口 IP 不在允许范围内。请检查代理规则，让站点直连或走国内出口。',
      level: 2,
    );
  }

  final foreignEgress =
      r.directEgress.status == EgressStatus.foreign ||
      r.proxyEgress?.status == EgressStatus.foreign;
  if (foreignEgress) {
    final which = r.directEgress.status == EgressStatus.foreign
        ? '直连出口 IP 在「${r.directEgress.location}」'
        : '系统代理出口 IP 在「${r.proxyEgress!.location}」';
    return NetworkVerdict(
      title: '站点当前无法访问',
      detail:
          '$which，和站点仅允许国内 IP 的限制冲突。'
          '如果代理处于 TUN / 全局模式，请在代理客户端把 103.51.147.112 与播放域名设为直连，'
          '或改用有国内出口的线路。',
      level: 2,
    );
  }

  final egressNote = r.directEgress.status == EgressStatus.domestic
      ? '直连出口是国内 IP（${r.directEgress.ip}，${r.directEgress.location}）'
      : '出口 IP 自检未完成';
  final proxyNote = p == null
      ? '未检测到系统代理或本机代理客户端'
      : '已自动识别${r.proxyRouteLabel}（${r.proxy}），经该代理也${_probeFailText(p)}';
  return NetworkVerdict(
    title: '站点当前无法访问',
    detail:
        '$egressNote；站点直连${_probeFailText(d)}，$proxyNote。'
        '直连与代理均无法连通时，可能是站点服务器或线路暂时故障，与代理开关无关，'
        '请稍后点「重新诊断」再试。',
    level: 2,
  );
}

/// 网络诊断：直连出口 / 代理出口 / 站点直连 / 站点经系统代理 四项并发探测。
class NetworkDiagnostics {
  NetworkDiagnostics._();

  static const Duration defaultTimeout = Duration(seconds: 6);

  /// 探测站点 `/channel/1.html` 是否可访问。[proxy] 为空走直连。
  static Future<SiteProbeResult> probeSite({
    String? proxy,
    String? proxyLabel,
    Duration timeout = defaultTimeout,
  }) async {
    final label = proxy == null ? null : (proxyLabel ?? '系统代理');
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..findProxy = proxy == null
          ? ((uri) => 'DIRECT')
          : ((uri) => 'PROXY $proxy');
    final sw = Stopwatch()..start();
    try {
      final req = await client
          .getUrl(Uri.parse('${SiteClient.baseUrl}/channel/1.html'))
          .timeout(timeout);
      req.headers.set('User-Agent', SiteClient.userAgent);
      req.headers.set(
        'Accept',
        'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      );
      final resp = await req.close().timeout(timeout);
      final status = resp.statusCode;
      await resp.drain<void>().timeout(timeout);
      sw.stop();
      return SiteProbeResult(
        viaProxy: proxy != null,
        statusCode: status,
        elapsedMs: sw.elapsedMilliseconds,
        detail: '',
        proxyLabel: label,
      );
    } on TimeoutException {
      return SiteProbeResult(
        viaProxy: proxy != null,
        statusCode: null,
        elapsedMs: sw.elapsedMilliseconds,
        detail: '连接超时（${timeout.inSeconds} 秒）',
        proxyLabel: label,
      );
    } on SocketException catch (e) {
      final timedOut = e.message.toLowerCase().contains('timed out');
      return SiteProbeResult(
        viaProxy: proxy != null,
        statusCode: null,
        elapsedMs: sw.elapsedMilliseconds,
        detail: timedOut
            ? '连接超时（${timeout.inSeconds} 秒）'
            : (e.message.isNotEmpty
                  ? e.message
                  : (e.osError?.message ?? '连接失败')),
        proxyLabel: label,
      );
    } on HandshakeException catch (e) {
      return SiteProbeResult(
        viaProxy: proxy != null,
        statusCode: null,
        elapsedMs: sw.elapsedMilliseconds,
        detail: 'HTTPS 握手失败：${e.message}',
        proxyLabel: label,
      );
    } catch (e) {
      return SiteProbeResult(
        viaProxy: proxy != null,
        statusCode: null,
        elapsedMs: sw.elapsedMilliseconds,
        detail: '$e',
        proxyLabel: label,
      );
    } finally {
      client.close(force: true);
    }
  }

  /// 运行完整诊断：自动识别 Windows 系统代理或本机代理客户端，四项并发探测。
  static Future<NetworkReport> run({
    String? proxy,
    Duration timeout = defaultTimeout,
    ProxyDetection? detection,
  }) async {
    final ProxyDetection effective;
    if (detection != null) {
      effective = detection;
    } else if (proxy != null) {
      effective = ProxyDetection(address: proxy, source: ProxySource.system);
    } else {
      effective = await ProxyAutoDetector.detect(force: true);
    }
    final effectiveProxy = effective.address;
    final proxyLabel = effective.isLocalApp ? '本机代理' : '系统代理';
    // 四项并发，避免依次超时把等待时间拉长到 20 秒以上。
    final directEgressF = NetworkCheck.checkEgressIp(timeout: timeout);
    final directSiteF = probeSite(proxy: null, timeout: timeout);
    final proxyEgressF = effectiveProxy == null
        ? Future<EgressInfo?>.value(null)
        : NetworkCheck.checkEgressIp(timeout: timeout, proxy: effectiveProxy);
    final proxySiteF = effectiveProxy == null
        ? Future<SiteProbeResult?>.value(null)
        : probeSite(
            proxy: effectiveProxy,
            proxyLabel: proxyLabel,
            timeout: timeout,
          );

    final directEgress = await directEgressF;
    final directSite = await directSiteF;
    final proxyEgress = await proxyEgressF;
    final proxySite = await proxySiteF;
    return NetworkReport(
      proxy: effectiveProxy,
      directEgress: directEgress,
      proxyEgress: proxyEgress,
      siteDirect: directSite,
      siteProxy: proxySite,
      proxySource: effective.source,
      proxyClientName: effective.clientName,
    );
  }
}