import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kekys/core/network_check.dart';
import 'package:kekys/core/network_diagnostics.dart';
import 'package:kekys/core/network_route.dart';

/// 极简 HTTP 代理：对任意请求返回 200。
class _FakeProxy {
  late ServerSocket _server;
  int hits = 0;

  String get hostPort => '127.0.0.1:${_server.port}';

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((socket) {
      socket.listen(
        (data) {
          if (hits == 0) {
            hits++;
            final bytes = utf8.encode('<html>ok</html>');
            socket.write(
              'HTTP/1.1 200 OK\r\n'
              'Content-Type: text/html; charset=utf-8\r\n'
              'Content-Length: ${bytes.length}\r\n'
              'Connection: close\r\n\r\n',
            );
            socket.add(bytes);
            socket.close();
          }
        },
        onError: (_) {},
      );
    });
  }

  Future<void> close() => _server.close();
}

Future<int> _unusedPort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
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

SiteProbeResult _probe({
  required bool viaProxy,
  int? status,
  String detail = '',
  String? label,
}) {
  return SiteProbeResult(
    viaProxy: viaProxy,
    statusCode: status,
    elapsedMs: 120,
    detail: detail,
    proxyLabel: label,
  );
}

const _netstatSample = '''
活动连接

  协议  本地地址          外部地址        状态           PID
  TCP    127.0.0.1:12450        0.0.0.0:0              LISTENING       9768
  TCP    0.0.0.0:7890           0.0.0.0:0              LISTENING       1234
  TCP    [::1]:10809            [::]:0                 LISTENING       2222
  TCP    192.168.3.5:139        0.0.0.0:0              LISTENING       4
  TCP    127.0.0.1:50000        127.0.0.1:12450        ESTABLISHED     9768
''';

const _tasklistSample = '''
"com.sakuracat.app.exe","17956","Console","1","80,000 K"
"core.exe","9768","Console","1","40,000 K"
"MpDefenderCoreService.exe","7028","Services","0","12,000 K"
''';

void main() {
  group('I12 本机代理客户端解析', () {
    test('netstat：只取 LISTENING 且是本机回环/通配监听的端口', () {
      final ports = parseNetstatListeners(_netstatSample);
      expect(ports.map((e) => e.address), [
        '127.0.0.1:12450',
        '127.0.0.1:7890',
        '[::1]:10809',
      ]);
      expect(ports.first.pid, 9768);
    });

    test('tasklist CSV：解析 PID 与进程名', () {
      final procs = parseTaskListCsv(_tasklistSample);
      expect(procs[17956], 'com.sakuracat.app.exe');
      expect(procs[9768], 'core.exe');
      expect(procs[7028], 'MpDefenderCoreService.exe');
    });

    test('代理客户端名称识别', () {
      expect(proxyClientNameFor('com.sakuracat.app.exe'), 'SakuraCat');
      expect(proxyClientNameFor('clash-verge.exe'), 'Clash / Mihomo');
      expect(proxyClientNameFor('mihomo.exe'), 'Clash / Mihomo');
      expect(proxyClientNameFor('v2rayN.exe'), 'v2rayN / Xray');
      expect(proxyClientNameFor('sing-box.exe'), 'sing-box');
      expect(proxyClientNameFor('core.exe'), '');
      expect(proxyClientNameFor('chrome.exe'), isNull);
    });

    test('候选端口：只保留代理进程监听，常用端口优先且识别 SakuraCat 名称', () {
      final netstat = '''
  TCP    127.0.0.1:12440        0.0.0.0:0              LISTENING       200
  TCP    127.0.0.1:12450        0.0.0.0:0              LISTENING       200
  TCP    127.0.0.1:7890         0.0.0.0:0              LISTENING       300
  TCP    127.0.0.1:55555        0.0.0.0:0              LISTENING       200
''';
      const tasklist = '''
"com.sakuracat.app.exe","100","Console","1","80,000 K"
"core.exe","200","Console","1","40,000 K"
"chrome.exe","300","Console","1","90,000 K"
''';
      final candidates = planLocalProxyCandidates(
        netstatOutput: netstat,
        taskListOutput: tasklist,
      );
      expect(candidates.map((e) => e.address), [
        '127.0.0.1:12450',
        '127.0.0.1:12440',
        '127.0.0.1:55555',
      ]);
      expect(candidates.every((e) => e.clientName == 'SakuraCat'), isTrue);
    });

    test('候选端口验证：按顺序取第一个可用代理，全部失败返回未检测到', () async {
      const tasklist = '''
"com.sakuracat.app.exe","100","Console","1","80,000 K"
"core.exe","200","Console","1","40,000 K"
''';
      const netstat = '''
  TCP    127.0.0.1:12440        0.0.0.0:0              LISTENING       200
  TCP    127.0.0.1:12450        0.0.0.0:0              LISTENING       200
''';
      final checked = <String>[];
      final found = await ProxyAutoDetector.detectFromSnapshot(
        netstatOutput: netstat,
        taskListOutput: tasklist,
        verify: (address) async {
          checked.add(address);
          return address == '127.0.0.1:12450';
        },
      );
      expect(checked, ['127.0.0.1:12450']);
      expect(found.hasProxy, isTrue);
      expect(found.isLocalApp, isTrue);
      expect(found.source, ProxySource.localApp);
      expect(found.address, '127.0.0.1:12450');
      expect(found.clientName, 'SakuraCat');
      expect(found.routeLabel, '本机代理（SakuraCat）');

      final none = await ProxyAutoDetector.detectFromSnapshot(
        netstatOutput: netstat,
        taskListOutput: tasklist,
        verify: (_) async => false,
      );
      expect(none.hasProxy, isFalse);
      expect(none.routeLabel, '未检测到代理');
    });

    test('verifyLocalHttpProxy：可用假代理通过，关闭端口失败', () async {
      final proxy = _FakeProxy();
      await proxy.start();
      try {
        expect(await verifyLocalHttpProxy(proxy.hostPort), isTrue);
        final dead = await _unusedPort();
        expect(
          await verifyLocalHttpProxy(
            '127.0.0.1:$dead',
            timeout: const Duration(milliseconds: 400),
          ),
          isFalse,
        );
      } finally {
        await proxy.close();
      }
    });
  });

  group('I12 诊断结论区分本机代理与系统代理', () {
    test('识别到本机代理但直连/代理均超时：说明与代理开关无关', () {
      final v = evaluateNetworkReport(
        NetworkReport(
          proxy: '127.0.0.1:12450',
          proxySource: ProxySource.localApp,
          proxyClientName: 'SakuraCat',
          directEgress: _egress(EgressStatus.domestic),
          proxyEgress: _egress(EgressStatus.domestic),
          siteDirect: _probe(viaProxy: false, detail: '连接超时（6 秒）'),
          siteProxy: _probe(
            viaProxy: true,
            detail: '连接超时（6 秒）',
            label: '本机代理',
          ),
        ),
      );
      expect(v.title, '站点当前无法访问');
      expect(v.detail, contains('已自动识别本机代理（SakuraCat）'));
      expect(v.detail, contains('127.0.0.1:12450'));
      expect(v.detail, contains('站点服务器或线路暂时故障'));
      expect(v.detail, contains('与代理开关无关'));
    });

    test('未识别到任何代理：明确提示系统代理和本机客户端都未发现', () {
      final v = evaluateNetworkReport(
        NetworkReport(
          proxy: null,
          directEgress: _egress(EgressStatus.domestic),
          proxyEgress: null,
          siteDirect: _probe(viaProxy: false, detail: '连接超时（6 秒）'),
          siteProxy: null,
        ),
      );
      expect(v.detail, contains('未检测到系统代理或本机代理客户端'));
    });

    test('只有本机代理可访问站点：提示智能模式会改走本机代理', () {
      final v = evaluateNetworkReport(
        NetworkReport(
          proxy: '127.0.0.1:12450',
          proxySource: ProxySource.localApp,
          proxyClientName: 'SakuraCat',
          directEgress: _egress(EgressStatus.domestic),
          proxyEgress: _egress(EgressStatus.domestic),
          siteDirect: _probe(viaProxy: false, detail: '连接超时（6 秒）'),
          siteProxy: _probe(
            viaProxy: true,
            status: 200,
            label: '本机代理',
          ),
        ),
      );
      expect(v.title, '站点可经本机代理访问');
      expect(v.level, 1);
      expect(v.detail, contains('SakuraCat'));
      expect(v.detail, contains('智能模式会自动改走本机代理'));
    });
  });
}