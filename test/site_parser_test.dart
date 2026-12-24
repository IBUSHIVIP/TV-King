import 'package:flutter_test/flutter_test.dart';
import 'package:kekys/data/site_parser.dart';
import 'package:kekys/data/site_repository.dart';

void main() {
  test('频道卡片：过滤隐藏假标题和占位图', () {
    const html = '''
<div class="module-item">
  <a href="/detail/434885.html" class="v-item">
    <div class="v-item-main">
      <div class="v-item-cover" id="itemCoverImg">
        <img class="lazy lazyload" data-original="https://vf.jzxjlj.com/images/p/logo_placeholder_vertical.png" src="https://vf.jzxjlj.com/images/p/logo_placeholder_vertical.png">
        <img class="lazy lazyload" data-original="/vod1/vod/cover/20261223/a.webp" src="https://vf.jzxjlj.com/images/p/logo_placeholder_vertical.png">
      </div>
      <div class="v-item-bottom"><span>HD</span></div>
    </div>
    <div class="v-item-footer">
      <div class="v-item-title" style="display: none">可可影视-kekys.com</div>
      <div class="v-item-title">奥兹・派尔曼读心魔术</div>
      <div class="v-item-title" style="display: none">可可影视-kekys.com</div>
    </div>
  </a>
</div>
<div class="module-item">
  <a href="/detail/434885.html" class="v-item"><div class="v-item-title">重复项</div></a>
</div>
''';
    final cards = SiteParser.parseVideoCards(html);
    expect(cards, hasLength(1));
    expect(cards.first.id, '434885');
    expect(cards.first.title, '奥兹・派尔曼读心魔术');
    expect(cards.first.cover, 'https://vres.jzxjlj.com/vod1/vod/cover/20261223/a.webp');
    expect(cards.first.note, 'HD');
  });

  test('搜索令牌与搜索结果解析', () {
    const home = '<form action="/search" method="get"><input type="hidden" name="t" value="abc123=="></form>';
    expect(SiteParser.findSearchToken(home), 'abc123==');

    const result = '''
<a href="/detail/317576.html" class="search-result-item">
  <div class="search-result-item-header"><div>电影</div></div>
  <div class="search-result-item-ctn">
    <div class="search-result-item-side"><div class="search-result-item-pic">
      <img data-original="/vod1/vod/cover/b.webp" src="placeholder">
      <img data-original="https://vf.jzxjlj.com/images/p/logo_placeholder_vertical.png">
    </div></div>
    <div class="search-result-item-main" id="vodInfo">
      <div class="title">奥德赛</div>
      <div class="tags"><span>2026</span>/<span>美国,英国</span>/<span>冒险,动作</span></div>
      <div class="actors"><span>马特·达蒙,汤姆·霍兰德</span></div>
    </div>
  </div>
</a>
''';
    final cards = SiteParser.parseSearch(result);
    expect(cards, hasLength(1));
    expect(cards.first.id, '317576');
    expect(cards.first.title, '奥德赛');
    expect(cards.first.category, '电影');
    expect(cards.first.cover, 'https://vres.jzxjlj.com/vod1/vod/cover/b.webp');
    expect(cards.first.meta, '2026 / 美国,英国 / 冒险,动作');
  });

  test('详情页：假标题过滤、线路与选集按顺序对应', () {
    const html = '''
<img src="https://vf.jzxjlj.com/vod_pc_static_kkdy/images/logo.png">
<img data-original="/vod1/vod/cover/site-banner.webp">
<div class="detail-pic"><img class="lazy lazyload" data-original="/vod1/vod/cover/20251225/ody.webp" src="placeholder"></div>
<div class="detail-title"><strong>𝕜𝕜𝕪𝕤𝟘𝟙.𝕔𝕠𝕞</strong><strong>奥德赛</strong><strong>𝕜𝕜𝕪𝕤𝟘𝟙.𝕔𝕠𝕞</strong></div>
<div class="detail-tags"><a href="#">2026</a><a href="#">美国</a><a href="#">动作</a></div>
<div class="detail-desc"><p>诺兰新片。</p></div>
<div class="detail-info-row"><div class="detail-info-row-side">导演:</div><div class="detail-info-row-main"><a href="#">克里斯托弗·诺兰</a></div></div>
<div class="detail-info-row"><div class="detail-info-row-side">演员:</div><div class="detail-info-row-main"><a href="#">马特·达蒙</a> / <a href="#">汤姆·霍兰德</a></div></div>
<a href="#" class="source-item source-item-active"><span class="source-item-label">4K</span><span class="source-item-sublabel">超清/秒播</span><i class="source-item-num">1</i></a>
<a href="#" class="source-item "><span class="source-item-label">大陆专用</span><span class="source-item-sublabel">高清</span><i class="source-item-num">2</i></a>
<div class="episode-list" style=""><a href="/play/317576-35-2916146.html" class="episode-item"><span>1080P</span></a></div>
<div class="episode-list" style="display: none;"><a href="/play/317576-43-2568029.html" class="episode-item"><span>HD中字</span></a></div>
''';
    final detail = SiteParser.parseDetail(html, id: '317576');
    expect(detail.title, '奥德赛');
    expect(detail.cover, 'https://vres.jzxjlj.com/vod1/vod/cover/20251225/ody.webp');
    expect(detail.tags, ['2026', '美国', '动作']);
    expect(detail.director, '克里斯托弗·诺兰');
    expect(detail.actors, '马特·达蒙 / 汤姆·霍兰德');
    expect(detail.description, '诺兰新片。');
    expect(detail.sources, hasLength(2));
    expect(detail.sources[0].name, '4K');
    expect(detail.sources[0].episodes.single.playPath, '/play/317576-35-2916146.html');
    expect(detail.sources[1].name, '大陆专用');
    expect(detail.sources[1].episodes.single.title, 'HD中字');
  });

  test('播放页：空 src 视为线路不可用', () {
    expect(
      SiteParser.parsePlayUrl('<script>const p = {src: "https://a.example.com/index.m3u8"};</script>'),
      'https://a.example.com/index.m3u8',
    );
    expect(SiteParser.parsePlayUrl('<script>const p = {src: ""};</script>'), isNull);
    expect(SiteParser.parsePlayUrl('<html></html>'), isNull);
  });

  test('影视库筛选页：筛选条件组、选中项、上一页/下一页', () {
    const html = '''
<div class="filter-box">
  <div class="filter-row">
    <div class="filter-row-side"><strong>类型:</strong></div>
    <div class="filter-row-main">
      <a href="/show/1-----3-1.html" class="filter-item filter-item-active">全部</a>
      <a href="/show/1-%E5%89%A7%E6%83%85----3-2.html" class="filter-item ">剧情</a>
    </div>
  </div>
  <div class="filter-row">
    <div class="filter-row-side"><strong>排序:</strong></div>
    <div class="filter-row-main">
      <a href="/show/1-----1-1.html" class="filter-item ">综合</a>
      <a href="/show/1-----2-1.html" class="filter-item ">最新</a>
    </div>
  </div>
</div>
<div class="module-item">
  <a href="/detail/317576.html" class="v-item">
    <div class="v-item-main"><div class="v-item-cover"><img data-original="/vod1/vod/cover/a.webp"></div><div class="v-item-bottom"><span>正片</span></div></div>
    <div class="v-item-footer"><div class="v-item-title">奥德赛</div></div>
  </a>
</div>
<div class="pagenation-box">
  <a href="/show/1-----3-1.html" class="page-item-prev">上一页</a>
  <a href="/show/1-----3-3.html" class="page-item-next">下一页</a>
</div>
''';
    final page = SiteParser.parseShow(html, page: 2);
    expect(page.page, 2);
    expect(page.filters, hasLength(2));
    expect(page.filters[0].label, '类型');
    expect(page.filters[0].options, hasLength(2));
    expect(page.filters[0].options[0].name, '全部');
    expect(page.filters[0].options[0].active, isTrue);
    expect(page.filters[0].options[1].active, isFalse);
    expect(
      page.filters[0].options[1].url,
      '/show/1-%E5%89%A7%E6%83%85----3-2.html',
    );
    expect(page.filters[1].label, '排序');
    expect(page.items, hasLength(1));
    expect(page.items.first.id, '317576');
    expect(page.items.first.title, '奥德赛');
    expect(page.prevUrl, '/show/1-----3-1.html');
    expect(page.nextUrl, '/show/1-----3-3.html');

    // 第 1 页没有「上一页」
    final first = SiteParser.parseShow(
      '<div class="pagenation-box"><a class="page-item-next" href="/show/1-----3-2.html">下一页</a></div>',
    );
    expect(first.prevUrl, isNull);
    expect(first.nextUrl, '/show/1-----3-2.html');

    // 页码从地址最后一段解析
    expect(SiteRepository.pageFromShowPath('/show/1------.html'), 1);
    expect(SiteRepository.pageFromShowPath('/show/1-----3-2.html'), 2);
    expect(SiteRepository.showUrl(2), '/show/2------.html');
  });
}