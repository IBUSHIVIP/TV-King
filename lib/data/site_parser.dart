import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../core/models.dart';

/// 站点 HTML 解析器（选择器集中在这里，站点改版时只改本文件）。
class SiteParser {
  SiteParser._();

  static final RegExp _detailRe = RegExp(r'/detail/(\d+)\.html');
  static final RegExp _playRe = RegExp(r'^/play/(\d+)-(\d+)-(\d+)\.html');
  static final RegExp _spaceRe = RegExp(r'\s+');
  // 页面里混有防屏蔽 / 占位用的假标题：𝕜𝕜𝕪𝕤𝟘𝟙.𝕔𝕠𝕞、可可影视-kekys.com 等
  static final RegExp _decoyRe = RegExp(
    r'(kkys|kekys|𝕜|𝕪|𝕤|𝟘|𝕔|𝕠|𝕞)',
    caseSensitive: false,
  );
  static final RegExp _searchTokenRe1 =
      RegExp(r'''name=["']t["'][^>]*value=["']([^"']+)["']''');
  static final RegExp _searchTokenRe2 =
      RegExp(r'''value=["']([^"']+)["'][^>]*name=["']t["']''');
  static final RegExp _playSrcRe = RegExp(r'''src\s*:\s*["']([^"']*)["']''');

  /// 把站点的相对封面路径 / 占位图处理成可用的绝对地址；占位图返回空串。
  static String _pickCover(Iterable<dom.Element> images) {
    for (final img in images) {
      final raw =
          (img.attributes['data-original'] ?? img.attributes['src'] ?? '')
              .trim();
      if (raw.isEmpty) continue;
      if (raw.contains('logo_placeholder')) continue;
      if (raw.startsWith('//')) return 'https:$raw';
      if (raw.startsWith('/')) return 'https://vres.jzxjlj.com$raw';
      return raw;
    }
    return '';
  }

  static String _clean(String? text) =>
      (text ?? '').replaceAll(_spaceRe, ' ').trim();

  static bool _isDecoy(String text) => _decoyRe.hasMatch(text);

  static String _pickVisibleTitle(dom.Element item) {
    for (final t in item.querySelectorAll('.v-item-title')) {
      final style = (t.attributes['style'] ?? '').replaceAll(' ', '').toLowerCase();
      if (style.contains('display:none')) continue;
      final text = _clean(t.text);
      if (text.isNotEmpty && !_isDecoy(text)) return text;
    }
    return '';
  }

  /// 频道页 / 首页的影片卡片（`div.module-item`）。按影片 id 去重、保持顺序。
  static List<VideoCard> parseVideoCards(String html) =>
      _cardsFromDoc(html_parser.parse(html));

  static List<VideoCard> _cardsFromDoc(dom.Document doc) {
    final cards = <VideoCard>[];
    final seen = <String>{};

    for (final item in doc.querySelectorAll('div.module-item')) {
      final link = item.querySelector('a.v-item');
      final href = link?.attributes['href'] ?? '';
      final m = _detailRe.firstMatch(href);
      if (m == null) continue;
      final id = m.group(1)!;
      if (!seen.add(id)) continue;

      final title = _pickVisibleTitle(item);
      if (title.isEmpty) continue;

      cards.add(
        VideoCard(
          id: id,
          title: title,
          cover: _pickCover(item.querySelectorAll('img')),
          note: _clean(item.querySelector('.v-item-bottom span')?.text),
        ),
      );
    }
    return cards;
  }

  /// 搜索结果（`a.search-result-item`）。
  static List<VideoCard> parseSearch(String html) {
    final doc = html_parser.parse(html);
    final cards = <VideoCard>[];
    final seen = <String>{};

    for (final item in doc.querySelectorAll('a.search-result-item')) {
      final href = item.attributes['href'] ?? '';
      final m = _detailRe.firstMatch(href);
      if (m == null) continue;
      final id = m.group(1)!;
      if (!seen.add(id)) continue;

      final title = _clean(item.querySelector('.title')?.text);
      if (title.isEmpty) continue;

      final tags = item
          .querySelectorAll('.tags span')
          .map((e) => _clean(e.text))
          .where((e) => e.isNotEmpty)
          .toList();
      final category = _clean(
        item.querySelector('.search-result-item-header div')?.text,
      );
      final actors = _clean(item.querySelector('.actors span')?.text);

      cards.add(
        VideoCard(
          id: id,
          title: title,
          cover: _pickCover(item.querySelectorAll('img')),
          category: category.isEmpty ? null : category,
          meta: tags.join(' / '),
          note: actors,
        ),
      );
    }
    return cards;
  }

  static final RegExp _colonRe = RegExp(r'[:：]\s*$');

  /// 影视库筛选页（`/show/...`）：筛选条件组、本页影片、上一页 / 下一页链接。
  static ShowPage parseShow(String html, {int page = 1}) {
    final doc = html_parser.parse(html);

    final filters = <FilterGroup>[];
    for (final row in doc.querySelectorAll('.filter-row')) {
      final label =
          _clean(row.querySelector('.filter-row-side')?.text).replaceAll(_colonRe, '');
      final options = <FilterOption>[];
      for (final a in row.querySelectorAll('a.filter-item')) {
        final href = (a.attributes['href'] ?? '').trim();
        final name = _clean(a.text);
        if (href.isEmpty || name.isEmpty) continue;
        final classes = (a.attributes['class'] ?? '').split(_spaceRe);
        options.add(
          FilterOption(
            name: name,
            url: href,
            active: classes.contains('filter-item-active'),
          ),
        );
      }
      if (options.isNotEmpty) {
        filters.add(FilterGroup(label: label.isEmpty ? '筛选' : label, options: options));
      }
    }

    final prev = doc.querySelector('a.page-item-prev')?.attributes['href'];
    final next = doc.querySelector('a.page-item-next')?.attributes['href'];

    return ShowPage(
      filters: filters,
      items: _cardsFromDoc(doc),
      prevUrl: (prev == null || prev.isEmpty) ? null : prev,
      nextUrl: (next == null || next.isEmpty) ? null : next,
      page: page,
    );
  }

  /// 首页搜索表单里的隐藏令牌 `t`。搜索必须带它，且每次会变。
  static String? findSearchToken(String html) {
    final m = _searchTokenRe1.firstMatch(html) ??
        _searchTokenRe2.firstMatch(html);
    return m?.group(1);
  }

  /// 详情页：标题、标签、演职员、简介、线路（`a.source-item`）与选集
  /// （`div.episode-list`）按顺序一一对应。
  static VideoDetail parseDetail(String html, {required String id}) {
    final doc = html_parser.parse(html);

    // 标题：.detail-title 里 strong 的偶数位（1-based）才显示，奇数位是假标题，
    // 这里仍再过滤一次假标题作保险。
    final strongs = doc.querySelectorAll('.detail-title strong');
    final candidates = <String>[];
    for (var i = 0; i < strongs.length; i++) {
      if (i.isOdd) {
        final text = _clean(strongs[i].text);
        if (text.isNotEmpty && !_isDecoy(text)) candidates.add(text);
      }
    }
    var title = candidates.join(' ');
    if (title.isEmpty) {
      for (final s in strongs) {
        final text = _clean(s.text);
        if (text.isNotEmpty && !_isDecoy(text)) {
          title = text;
          break;
        }
      }
    }

    final tags = doc
        .querySelectorAll('.detail-tags a')
        .map((e) => _clean(e.text))
        .where((e) => e.isNotEmpty)
        .toList();

    final description = _clean(doc.querySelector('.detail-desc')?.text);

    var director = '';
    var actors = '';
    for (final row in doc.querySelectorAll('.detail-info-row')) {
      final side = _clean(row.querySelector('.detail-info-row-side')?.text);
      final names = row
          .querySelectorAll('.detail-info-row-main a')
          .map((e) => _clean(e.text))
          .where((e) => e.isNotEmpty)
          .join(' / ');
      if (side.startsWith('导演')) director = names;
      if (side.startsWith('演员') || side.startsWith('主演')) actors = names;
    }

    final sourceNodes = doc.querySelectorAll('a.source-item');
    final listNodes = doc.querySelectorAll('div.episode-list');
    final pairCount = sourceNodes.length < listNodes.length
        ? sourceNodes.length
        : listNodes.length;
    final sources = <PlaySource>[];
    for (var i = 0; i < pairCount; i++) {
      final s = sourceNodes[i];
      final name = _clean(s.querySelector('.source-item-label')?.text);
      final subtitle = _clean(s.querySelector('.source-item-sublabel')?.text);
      final episodes = <Episode>[];
      for (final a in listNodes[i].querySelectorAll('a.episode-item')) {
        final href = a.attributes['href'] ?? '';
        if (!_playRe.hasMatch(href)) continue;
        final epNo = episodes.length + 1;
        final label = _clean(a.text);
        episodes.add(
          Episode(
            index: epNo,
            title: label.isEmpty ? '第$epNo集' : label,
            playPath: href,
          ),
        );
      }
      if (episodes.isEmpty) continue;
      sources.add(
        PlaySource(
          name: name.isEmpty ? '线路${sources.length + 1}' : name,
          subtitle: subtitle,
          episodes: episodes,
        ),
      );
    }

    return VideoDetail(
      id: id,
      title: title.isEmpty ? '未知影片' : title,
      cover: _pickCover(doc.querySelectorAll('.detail-pic img')),
      tags: tags,
      director: director,
      actors: actors,
      description: description,
      sources: sources,
    );
  }

  /// 播放页内嵌的 m3u8 地址。返回 null 表示没有可播地址
  /// （空串 = 该线路仅 APP 可看 / 线路失效）。
  static String? parsePlayUrl(String html) {
    final m = _playSrcRe.firstMatch(html);
    if (m == null) return null;
    final url = m.group(1)!.trim().replaceAll('&amp;', '&');
    return url.isEmpty ? null : url;
  }
}