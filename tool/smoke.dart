// 主链路冒烟脚本（不依赖 Flutter UI，直接复用 lib/data 与 lib/core）：
//   dart run tool/smoke.dart
// 验证：频道页 → 详情页 → 播放页解析 m3u8 → m3u8 可直连；以及搜索链路。
import 'dart:convert';
import 'dart:io';

import 'package:kekys/core/site_client.dart';
import 'package:kekys/data/site_repository.dart';

Future<void> main() async {
  final repo = SiteRepository();

  // 1. 频道页
  for (final entry in SiteRepository.channels.entries) {
    final sw = Stopwatch()..start();
    try {
      final cards = await repo.fetchChannel(entry.key);
      final first = cards.first;
      stdout.writeln(
        '[频道 ${entry.key} ${entry.value}] ${cards.length} 部 / ${sw.elapsedMilliseconds}ms / '
        '首部: ${first.title} (id=${first.id}, note=${first.note}, cover=${first.cover.isEmpty ? "无" : "有"})',
      );
    } catch (e) {
      stdout.writeln('[频道 ${entry.key} ${entry.value}] 失败: $e');
    }
  }

  // 2. 搜索
  try {
    final results = await repo.search('奥德赛');
    stdout.writeln('[搜索 奥德赛] ${results.length} 部, 首个: ${results.first.title} (id=${results.first.id})');
  } catch (e) {
    stdout.writeln('[搜索 奥德赛] 失败: $e');
  }

  // 3. 详情 + 逐条线路解析播放地址
  final detail = await repo.fetchDetail('317576');
  stdout.writeln(
    '[详情 317576] 标题=${detail.title} | 标签=${detail.tags.join(",")} | 导演=${detail.director} | '
    '简介=${detail.description.length}字 | 线路数=${detail.sources.length}',
  );
  var okCount = 0;
  for (final source in detail.sources) {
    final ep = source.episodes.first;
    try {
      final url = await repo.resolvePlayUrl(ep.playPath);
      if (url == null) {
        stdout.writeln('  线路 ${source.name}(${source.subtitle}) -> 空地址（不可用）');
      } else {
        okCount++;
        stdout.writeln('  线路 ${source.name}(${source.subtitle}) -> $url');
      }
    } catch (e) {
      stdout.writeln('  线路 ${source.name} 解析失败: $e');
    }
  }
  stdout.writeln('[详情 317576] 可解析线路 $okCount / ${detail.sources.length}');

  // 4. m3u8 直连检查（用与客户端一致的 HttpClient 配置）
  final http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..badCertificateCallback = ((cert, host, port) => true)
    ..findProxy = ((uri) => 'DIRECT');
  for (final source in detail.sources.take(3)) {
    final url = await repo.resolvePlayUrl(source.episodes.first.playPath);
    if (url == null) continue;
    try {
      final req = await http.getUrl(Uri.parse(url));
      final resp = await req.close().timeout(const Duration(seconds: 15));
      final body = await resp.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
      stdout.writeln('[m3u8 ${source.name}] HTTP ${resp.statusCode} 含#EXTM3U=${body.contains('#EXTM3U')}');
    } catch (e) {
      stdout.writeln('[m3u8 ${source.name}] 请求失败: $e');
    }
  }
  stdout.writeln('[出口直连] base=${SiteClient.baseUrl}（findProxy=DIRECT）');
  exit(0);
}