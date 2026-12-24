import '../core/app_log.dart';
import '../core/models.dart';
import '../core/site_client.dart';
import 'site_parser.dart';

/// 业务入口：把站点各页面转成模型。
class SiteRepository {
  SiteRepository({SiteClient? client}) : client = client ?? SiteClient();

  final SiteClient client;

  static const Map<int, String> channels = {
    1: '电影',
    2: '电视剧',
    3: '动漫',
    4: '综艺',
    6: '短剧',
  };

  Future<List<VideoCard>> fetchChannel(int channelId) async {
    final html = await client.getHtml('/channel/$channelId.html');
    final cards = SiteParser.parseVideoCards(html);
    if (cards.isEmpty) {
      AppLog.e('parse', '频道 $channelId 解析结果为空（html ${html.length} chars），站点可能已改版');
      throw const SiteException('页面解析结果为空，站点可能已改版');
    }
    return cards;
  }

  /// 影视库入口地址：`/show/{type}-{class}-{area}-{lang}-{year}-{order}-{page}.html`。
  static String showUrl(int channelId) => '/show/$channelId------.html';

  /// 从 `/show/...-3-2.html` 这样的地址里取页码；没有页码时为第 1 页。
  static int pageFromShowPath(String path) {
    final name = path.split('/').last.replaceAll('.html', '');
    final last = name.split('-').last;
    return int.tryParse(last) ?? 1;
  }

  Future<ShowPage> fetchShow(String path) async {
    final html = await client.getHtml(path, ttl: const Duration(minutes: 2));
    final page = SiteParser.parseShow(html, page: pageFromShowPath(path));
    if (page.items.isEmpty && page.filters.isEmpty) {
      AppLog.e('parse', '影视库 $path 解析结果为空（html ${html.length} chars），站点可能已改版');
      throw const SiteException('页面解析结果为空，站点可能已改版');
    }
    return page;
  }

  Future<List<VideoCard>> search(String keyword) async {
    var result = await _searchOnce(keyword, forceToken: false);
    if (result.isEmpty) {
      // 令牌可能过期：强制刷新首页令牌再试一次。
      result = await _searchOnce(keyword, forceToken: true);
    }
    return result;
  }

  Future<List<VideoCard>> _searchOnce(
    String keyword, {
    required bool forceToken,
  }) async {
    final home = await client.getHtml(
      '/',
      ttl: const Duration(minutes: 2),
      force: forceToken,
    );
    final token = SiteParser.findSearchToken(home);
    if (token == null) {
      AppLog.e('parse', '首页未找到搜索令牌 t，站点可能已改版');
      throw const SiteException('未找到搜索令牌 t，站点可能已改版');
    }
    final path =
        '/search?k=${Uri.encodeComponent(keyword)}&t=${Uri.encodeComponent(token)}';
    final html = await client.getHtml(path, force: true);
    return SiteParser.parseSearch(html);
  }

  Future<VideoDetail> fetchDetail(String id) async {
    final html = await client.getHtml(
      '/detail/$id.html',
      ttl: const Duration(minutes: 10),
    );
    final detail = SiteParser.parseDetail(html, id: id);
    if (detail.sources.isEmpty) {
      AppLog.w('parse', '详情 $id 没有解析到播放线路（html ${html.length} chars）');
      throw const SiteException('该影片暂无可用播放线路（站点未提供资源，或页面已改版）');
    }
    return detail;
  }

  /// 解析某个播放页得到 m3u8 地址；null 表示该线路不可用（APP 专属/失效）。
  Future<String?> resolvePlayUrl(String playPath) async {
    final html = await client.getHtml(
      playPath,
      ttl: const Duration(minutes: 5),
    );
    return SiteParser.parsePlayUrl(html);
  }
}