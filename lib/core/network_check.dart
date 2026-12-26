import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 出口 IP 归属：国内（大陆）/ 境外（含港澳台）/ 检测失败。
enum EgressStatus { domestic, foreign, unknown }

/// 出口 IP 自检结果。
class EgressInfo {
  final EgressStatus status;
  final String ip;
  final String location;
  final String message;

  const EgressInfo({
    required this.status,
    required this.ip,
    required this.location,
    required this.message,
  });

  bool get shouldWarn => status != EgressStatus.domestic;
}

class IpLocation {
  final String ip;
  final List<String> regions;

  const IpLocation({required this.ip, required this.regions});

  String get locationLabel =>
      regions.where((e) => e.trim().isNotEmpty).join(' ');
}

/// 解析 `https://myip.ipip.net/` 的文本返回：
/// `当前 IP：111.26.215.21  来自于：中国 吉林 长春  移动`
IpLocation? parseIpipText(String body) {
  final m = RegExp(
    r'当前\s*IP[：:]\s*([0-9a-fA-F\.:]+)\s+来自于[：:]\s*(.+)',
  ).firstMatch(body);
  if (m == null) return null;
  final ip = m.group(1)!.trim();
  final rest = m.group(2)!.trim();
  final regions = rest
      .split(RegExp(r'\s+'))
      .where((e) => e.trim().isNotEmpty)
      .toList(growable: false);
  if (ip.isEmpty || regions.isEmpty) return null;
  return IpLocation(ip: ip, regions: regions);
}

/// 解析 `https://myip.ipip.net/json` 的 JSON 返回：
/// `{"ret":"ok","data":{"ip":"...","location":["中国","吉林","长春","","移动"]}}`
IpLocation? parseIpipJson(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final data = decoded['data'];
    if (data is! Map) return null;
    final ip = (data['ip'] ?? '').toString().trim();
    final rawLoc = data['location'];
    if (ip.isEmpty || rawLoc is! List) return null;
    final regions = rawLoc
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (regions.isEmpty) return null;
    return IpLocation(ip: ip, regions: regions);
  } catch (_) {
    return null;
  }
}

/// 按 ipip 的归属地列表判断是否中国大陆 IP。
/// 港澳台（哪怕一级归属写着「中国」）也算境外。
EgressStatus classifyRegions(List<String> regions) {
  if (regions.isEmpty) return EgressStatus.unknown;
  final country = regions.first.trim();
  if (country != '中国') return EgressStatus.foreign;
  const special = ['香港', '台湾', '澳門', '澳门'];
  for (final r in regions) {
    for (final s in special) {
      if (r.contains(s)) return EgressStatus.foreign;
    }
  }
  return EgressStatus.domestic;
}

EgressInfo _evaluate(IpLocation loc, {bool viaProxy = false}) {
  final label = loc.locationLabel;
  final status = classifyRegions(loc.regions);
  if (status == EgressStatus.domestic) {
    return EgressInfo(
      status: EgressStatus.domestic,
      ip: loc.ip,
      location: label,
      message: '${viaProxy ? '系统代理出口 IP' : '出口 IP'} ${loc.ip}（$label），国内线路正常。',
    );
  }
  return EgressInfo(
    status: EgressStatus.foreign,
    ip: loc.ip,
    location: label,
    message: viaProxy
        ? '系统代理出口 IP 位于「$label」。站点仅对国内 IP 开放：请把本站加入代理直连规则，或切换到可走国内出口的线路 / 关闭代理。'
        : '检测到直连出口 IP 位于「$label」，站点仅对国内 IP 开放。若正在使用代理或 TUN，TV King 会自动尝试直连或改走系统代理；若仍无法加载，请把本站加入代理直连规则，或到「设置与关于 → 网络与代理」运行诊断。',
  );
}

/// 出口 IP 自检与网络诊断基础探测。
///
/// 站点只对国内 IP 开放：这里用独立 HttpClient 访问 ipip.net，返回境外 IP 时
/// 由首页给出提示；[proxy] 为空时直连，非空时用于检测系统代理出口归属。
class NetworkCheck {
  NetworkCheck._();

  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const EgressInfo unknownResult = EgressInfo(
    status: EgressStatus.unknown,
    ip: '',
    location: '',
    message: '出口 IP 自检未完成（检测服务不可达）。如页面加载失败，请到「设置与关于 → 网络与代理」运行诊断。',
  );

  /// 检测出口 IP 归属；[proxy] 为 null 时直连（`DIRECT`），
  /// 否则经 `host:port` 系统代理访问（用于网络诊断的代理出口检测）。
  static Future<EgressInfo> checkEgressIp({
    Duration timeout = const Duration(seconds: 8),
    String? proxy,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..findProxy = proxy == null
          ? ((uri) => 'DIRECT')
          : ((uri) => 'PROXY $proxy');

    Future<String?> fetch(String url) async {
      try {
        final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
        req.headers.set('User-Agent', _ua);
        req.headers.set('Accept', '*/*');
        final res = await req.close().timeout(timeout);
        if (res.statusCode != 200) return null;
        return await res.transform(utf8.decoder).join().timeout(timeout);
      } catch (_) {
        return null;
      }
    }

    try {
      final text = await fetch('https://myip.ipip.net/');
      if (text != null) {
        final loc = parseIpipText(text);
        if (loc != null) return _evaluate(loc, viaProxy: proxy != null);
      }
      final json = await fetch('https://myip.ipip.net/json');
      if (json != null) {
        final loc = parseIpipJson(json);
        if (loc != null) return _evaluate(loc, viaProxy: proxy != null);
      }
      return unknownResult;
    } finally {
      client.close(force: true);
    }
  }
}