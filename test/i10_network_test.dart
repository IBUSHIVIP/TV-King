import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kekys/core/local_store.dart';
import 'package:kekys/core/network_check.dart';
import 'package:kekys/core/network_diagnostics.dart';
import 'package:kekys/core/network_route.dart';
import 'package:kekys/core/site_client.dart';

/// 极简 HTTP 代理：接受任意请求，读到头后返回指定状态与正文。
class _FakeProxy {
  late ServerSocket _server;
  int hits = 0;
  int status = 200;
  String body = '<html>via-proxy</html>';

  int get port => _server.port;
  String get hostPort => '127.0.0.1:$port';

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((socket) {
      hits++;
      final buf = <int>[];
      var responded = false;
      socket.listen(
        (data) {
          if (responded) return;
          buf.addAll(data);
          if (!latin1.decode(buf).contains('\r\n\r\n')) return;
          responded = true;
          final bytes = utf8.encode(body);
          socket.write(
            'HTTP/1.1 $status ${status == 200 ? 'OK' : 'Error'}\r\n'
            'Content-Type: text/html; charset=utf-8\r\n'
            'Content-Length: ${bytes.length}\r\n'
            'Connection: close\r\n\r\n',
          );
          socket.add(bytes);
          socket.close();
        },
        onError: (_) {},
        onDone: () {
          if (!responded) socket.destroy();
        },
      );
    });
  }

  Future<void> close() => _server.close();
}

class _SiteServer {
  late HttpServer _server;
  int hits = 0;
  int status;
  String body;

  _SiteServer({this.status = 200, this.body = '<html>direct-ok</html>'});

  int get port => _server.port;
  String get baseUrl => 'http://127.0.0.1:$port';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((req) async {
      hits++;
      req.response.statusCode = status;
      req.response.headers.contentType = ContentType.html;
      req.response.write(body);
      await req.response.close();
    });
  }

  Future<void> close() => _server.close(force: true);
}

Future<int> _unusedPort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}

SiteProbeResult _probe({
  required bool viaProxy,
  int? status,
  String detail = '',
}) {
  return SiteProbeResult(
    viaProxy: viaProxy,
    statusCode: status,
    elapsedMs: 120,
    detail: detail,
  );
}

EgressInfo _egress(EgressStatus status,
    {String ip = '111.26.215.21', String loc = '中国 吉林 长春 移动'}) {
  return EgressInfo(
    status: status,
    ip: status == EgressStatus.unknown ? '' : ip,
    location: status == EgressStatus.unknown ? '' : loc,
    message: 'test',
  );
}

void main() {
  setUp(() => SiteNetwork.setActiveProxy(null));
  tearDown(() => SiteNetwork.setActiveProxy(null));

  group('I10 系统代理规范化', () {
    test('带协议、端口路径、多协议串都能取出 host:port', () {
      expect(normalizeSystemProxy('http://127.0.0.1:12450'), '127.0.0.1:12450');
      expect(normalizeSystemProxy('127.0.0.1:12450/'), '127.0.0.1:12450');
      expect(
        normalizeSystemProxy('http=127.0.0.1:7890;https=127.0.0.1:7891'),
        '127.0.0.1:7891',
      );
      expect(
        normalizeSystemProxy('user:pass@127.0.0.1:7890'),
        '127.0.0.1:7890',
      );
      expect(normalizeSystemProxy('   '), isNull);
      expect(normalizeSystemProxy('socks=127.0.0.1:1080'), isNull);
    });

    test('线路模式解析与标签', () {
      expect(SiteRouteModeLabels.parse('auto'), SiteRouteMode.auto);
      expect(SiteRouteModeLabels.parse('direct'), SiteRouteMode.direct);
      expect(SiteRouteModeLabels.parse('systemProxy'), SiteRouteMode.systemProxy);
      expect(SiteRouteModeLabels.parse('oops'), SiteRouteMode.auto);
      expect(SiteRouteMode.auto.label, '智能（推荐）');
    });

    test('尝试顺序：直连优先 / 代理优先 / 无代理', () {
      expect(
        planSiteRouteAttempts(
          mode: SiteRouteMode.auto,
          systemProxy: null,
          preferProxy: false,
        ).map((e) => e.viaProxy),
        [false],
      );
      expect(
        planSiteRouteAttempts(
          mode: SiteRouteMode.auto,
          systemProxy: '127.0.0.1:7890',
          preferProxy: false,
        ).map((e) => e.viaProxy),
        [false, true],
      );
      expect(
        planSiteRouteAttempts(
          mode: SiteRouteMode.auto,
          systemProxy: '127.0.0.1:7890',
          preferProxy: true,
        ).map((e) => e.viaProxy),
        [true, false],
      );
      expect(
        planSiteRouteAttempts(
          mode: SiteRouteMode.systemProxy,
          systemProxy: '127.0.0.1:7890',
          preferProxy: false,
        ).map((e) => e.viaProxy),
        [true, false],
      );
      expect(
        planSiteRouteAttempts(
          mode: SiteRouteMode.direct,
          systemProxy: '127.0.0.1:7890',
          preferProxy: true,
        ).map((e) => e.viaProxy),
        [false],
      );
    });
  });

  group('I10 SiteClient 代理回退', () {
    test('直连可用时永不经过代理，且不设置 activeProxy', () async {
      final site = _SiteServer();
      final proxy = _FakeProxy();
      await site.start();
      await proxy.start();
      final client = SiteClient(
        baseUrl: site.baseUrl,
        proxyDetector: ({bool force = false}) async => proxy.hostPort,
        routeMode: () => SiteRouteMode.auto,
        connectionTimeout: const Duration(seconds: 1),
        requestTimeout: const Duration(seconds: 3),
      );
      try {
        final html = await client.getHtml('/channel/1.html');
        expect(html, '<html>direct-ok</html>');
        expect(proxy.hits, 0);
        expect(site.hits, 1);
        expect(SiteNetwork.activeProxy, isNull);
      } finally {
        client.close();
        await proxy.close();
        await site.close();
      }
    });

    test('自动模式：直连失败 → 回退系统代理，并让后续请求优先代理', () async {
      final deadPort = await _unusedPort();
      final proxy = _FakeProxy();
      await proxy.start();
      final client = SiteClient(
        baseUrl: 'http://127.0.0.1:$deadPort',
        proxyDetector: ({bool force = false}) async => proxy.hostPort,
        routeMode: () => SiteRouteMode.auto,
        connectionTimeout: const Duration(seconds: 1),
        requestTimeout: const Duration(seconds: 3),
      );
      try {
        final html = await client.getHtml('/channel/1.html');
        expect(html, '<html>via-proxy</html>');
        expect(proxy.hits, 1);
        expect(SiteNetwork.activeProxy, proxy.hostPort);
        expect(SiteNetwork.activeProxyUrl, 'http://${proxy.hostPort}');

        // 第二次（不同路径、force 绕过缓存）：直接先走代理，仍成功。
        final html2 = await client.getHtml(
          '/channel/2.html',
          force: true,
        );
        expect(html2, '<html>via-proxy</html>');
        expect(proxy.hits, 2);
      } finally {
        client.close();
        await proxy.close();
      }
    });

    test('始终直连模式：即使代理可用也不回退', () async {
      final deadPort = await _unusedPort();
      final proxy = _FakeProxy();
      await proxy.start();
      final client = SiteClient(
        baseUrl: 'http://127.0.0.1:$deadPort',
        proxyDetector: ({bool force = false}) async => proxy.hostPort,
        routeMode: () => SiteRouteMode.direct,
        connectionTimeout: const Duration(seconds: 1),
        requestTimeout: const Duration(seconds: 2),
      );
      try {
        await expectLater(
          client.getHtml('/channel/1.html'),
          throwsA(
            isA<SiteException>().having(
              (e) => e.message,
              'message',
              allOf(contains('网络连接失败'), contains('当前未检测到可用代理')),
            ),
          ),
        );
        expect(proxy.hits, 0);
        expect(SiteNetwork.activeProxy, isNull);
      } finally {
        client.close();
        await proxy.close();
      }
    });

    test('站点返回 503：直接报告服务器不可用，不再尝试代理', () async {
      final site = _SiteServer(status: 503, body: 'upstream timeout');
      final proxy = _FakeProxy();
      await site.start();
      await proxy.start();
      final client = SiteClient(
        baseUrl: site.baseUrl,
        proxyDetector: ({bool force = false}) async => proxy.hostPort,
        routeMode: () => SiteRouteMode.auto,
        connectionTimeout: const Duration(seconds: 1),
        requestTimeout: const Duration(seconds: 2),
      );
      try {
        await expectLater(
          client.getHtml('/channel/1.html'),
          throwsA(
            isA<SiteException>().having(
              (e) => e.message,
              'message',
              allOf(contains('HTTP 503'), contains('与本地网络或代理无关')),
            ),
          ),
        );
        expect(proxy.hits, 0);
        expect(site.hits, 1);
      } finally {
        client.close();
        await proxy.close();
        await site.close();
      }
    });

    test('系统代理优先模式：代理不可用时回退直连', () async {
      final site = _SiteServer();
      final deadProxyPort = await _unusedPort();
      await site.start();
      final client = SiteClient(
        baseUrl: site.baseUrl,
        proxyDetector: ({bool force = false}) async =>
            '127.0.0.1:$deadProxyPort',
        routeMode: () => SiteRouteMode.systemProxy,
        connectionTimeout: const Duration(seconds: 1),
        requestTimeout: const Duration(seconds: 2),
      );
      try {
        final html = await client.getHtml('/channel/1.html');
        expect(html, '<html>direct-ok</html>');
        expect(SiteNetwork.activeProxy, isNull);
      } finally {
        client.close();
        await site.close();
      }
    });

    test('失败文案区分「只直连失败」与「直连+代理都失败」', () {
      final onlyDirect = buildSiteConnectFailureMessage(
        failures: ['直连：连接超时（7 秒）'],
        proxy: '127.0.0.1:7890',
      );
      expect(onlyDirect, contains('当前未检测到可用代理'));
      final both = buildSiteConnectFailureMessage(
        failures: ['直连：连接超时（7 秒）', '系统代理（127.0.0.1:7890）：连接超时（7 秒）'],
        proxy: '127.0.0.1:7890',
      );
      expect(both, contains('直连与代理'));
      expect(both, contains('网络诊断'));
    });
  });

  group('I10 线路模式持久化', () {
    test('默认智能，修改后写入 state.json 并恢复', () async {
      final dir = Directory.systemTemp.createTempSync('tvking_i10_store_');
      try {
        final store = await LocalStore.init(dir: dir.path);
        expect(store.siteRouteMode, SiteRouteMode.auto);
        var notified = 0;
        store.addListener(() => notified++);
        store.setSiteRouteMode(SiteRouteMode.systemProxy);
        expect(notified, 1);
        await store.flush();

        final reopened = await LocalStore.init(dir: dir.path);
        expect(reopened.siteRouteMode, SiteRouteMode.systemProxy);
        reopened.setSiteRouteMode(SiteRouteMode.direct);
        await reopened.flush();
        final again = await LocalStore.init(dir: dir.path);
        expect(again.siteRouteMode, SiteRouteMode.direct);
      } finally {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });
  });

  group('I10 网络诊断结论', () {
    test('直连 200 → 正常', () {
      final v = evaluateNetworkReport(
        NetworkReport(
          proxy: null,
          directEgress: _egress(EgressStatus.domestic),
          proxyEgress: null,
          siteDirect: _probe(viaProxy: false, status: 200),
          siteProxy: null,
        ),
      );
      expect(v.title, '站点直连正常');
      expect(v.level, 0);
    });

    test('直连失败 + 代理 200 → 可经系统代理访问', () {
      final v = evaluateNetworkReport(
        NetworkReport(
          proxy: '127.0.0.1:12450',
          directEgress: _egress(EgressStatus.domestic),
          proxyEgress: _egress(EgressStatus.domestic),
          siteDirect: _probe(viaProxy: false, detail: '连接超时（6 秒）'),
          siteProxy: _probe(viaProxy: true, status: 200),
        ),
      );
      expect(v.title, '站点可经系统代理访问');
      expect(v.level, 1);
      expect(v.detail, contains('智能模式会自动改走系统代理'));
    });

    test('两边都 503 → 判定站点服务器故障，不归咎代理', () {
      final v = evaluateNetworkReport(
        NetworkReport(
          proxy: '127.0.0.1:12450',
          directEgress: _egress(EgressStatus.domestic),
          proxyEgress: _egress(EgressStatus.domestic),
          siteDirect: _probe(viaProxy: false, status: 503),
          siteProxy: _probe(viaProxy: true, status: 503),
        ),
      );
      expect(v.title, '站点服务器暂时不可用');
      expect(v.detail, contains('和本地代理开关无关'));
      expect(v.level, 2);
    });

    test('两边都超时且直连出口国内 → 提示站点或线路故障', () {
      final v = evaluateNetworkReport(
        NetworkReport(
          proxy: '127.0.0.1:12450',
          directEgress: _egress(EgressStatus.domestic),
          proxyEgress: _egress(EgressStatus.domestic),
          siteDirect: _probe(viaProxy: false, detail: '连接超时（6 秒）'),
          siteProxy: _probe(viaProxy: true, detail: '连接超时（6 秒）'),
        ),
      );
      expect(v.title, '站点当前无法访问');
      expect(v.detail, contains('出口是国内 IP'));
      expect(v.detail, contains('站点服务器或线路暂时故障'));
    });

    test('直连出口境外 → 提示代理/TUN 与国内 IP 限制', () {
      final v = evaluateNetworkReport(
        NetworkReport(
          proxy: null,
          directEgress: _egress(
            EgressStatus.foreign,
            ip: '104.28.1.1',
            loc: '美国 加利福尼亚 洛杉矶',
          ),
          proxyEgress: null,
          siteDirect: _probe(viaProxy: false, detail: '连接超时（6 秒）'),
          siteProxy: null,
        ),
      );
      expect(v.detail, contains('仅允许国内 IP'));
      expect(v.detail, contains('103.51.147.112'));
    });

    test('HTTP 403 → 站点拒绝访问', () {
      final v = evaluateNetworkReport(
        NetworkReport(
          proxy: null,
          directEgress: _egress(EgressStatus.domestic),
          proxyEgress: null,
          siteDirect: _probe(viaProxy: false, status: 403),
          siteProxy: null,
        ),
      );
      expect(v.title, '站点拒绝访问');
      expect(v.level, 2);
    });
  });
}