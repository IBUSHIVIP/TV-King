import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kekys/core/local_store.dart';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('kekys_store_test_');
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('线路排序：可播 > 未尝试 > 播过也失败过 > 只失败过，同档保持原顺序', () async {
    final store = await LocalStore.init(dir: tmp.path);
    const names = ['4K', '大陆专用', 'SLL线路', 'FF线路'];

    // 全未尝试：保序
    expect(store.rankedSourceIndices('317576', names), [0, 1, 2, 3]);

    // 4K 解析不到地址 → 排到最后
    store.markSourceResult('317576', '4K', false);
    expect(store.rankedSourceIndices('317576', names), [1, 2, 3, 0]);

    // SLL 成功过一次 → 排到最前
    store.markSourceResult('317576', 'SLL线路', true);
    expect(store.rankedSourceIndices('317576', names), [2, 1, 3, 0]);

    // SLL 后来也失败过 → 降到「播过也失败过」档：排在两条未尝试线路后面、只失败过的 4K 前面
    store.markSourceResult('317576', 'SLL线路', false);
    expect(store.rankedSourceIndices('317576', names), [1, 3, 2, 0]);

    // 再成功一次 → fail 清零，恢复最高优先级
    store.markSourceResult('317576', 'SLL线路', true);
    expect(store.rankedSourceIndices('317576', names), [2, 1, 3, 0]);

    // 不同影片的记录互不影响
    expect(store.rankedSourceIndices('434885', names), [0, 1, 2, 3]);
  });

  test('进度与设置写入后可重新读出', () async {
    final store = await LocalStore.init(dir: tmp.path);
    store.savePlayback(
      videoId: '317576',
      title: '奥德赛',
      cover: 'https://example.invalid/a.jpg',
      sourceName: 'SLL线路',
      episodeIndex: 2,
      positionMs: 123456,
      durationMs: 7200000,
    );
    store.setVolume(65);
    store.setRate(1.5);
    await store.flush();

    final reloaded = await LocalStore.init(dir: tmp.path);
    final rec = reloaded.playbackFor('317576');
    expect(rec, isNotNull);
    expect(rec!.title, '奥德赛');
    expect(rec.sourceName, 'SLL线路');
    expect(rec.episodeIndex, 2);
    expect(rec.positionMs, 123456);
    expect(rec.durationMs, 7200000);
    expect(reloaded.volume, 65);
    expect(reloaded.rate, 1.5);
    expect(reloaded.playbackFor('不存在的影片'), isNull);
  });

  test('损坏的状态文件不抛异常，退回空状态', () async {
    await Directory('${tmp.path}${Platform.pathSeparator}kekys')
        .create(recursive: true);
    await File('${tmp.path}${Platform.pathSeparator}kekys${Platform.pathSeparator}state.json')
        .writeAsString('{not json');
    final store = await LocalStore.init(dir: tmp.path);
    expect(store.playbackFor('x'), isNull);
    expect(store.rate, 1.0);
    expect(store.volume, 100);
  });

  test('播放时间格式化', () {
    expect(formatPlaybackTime(0), '00:00');
    expect(formatPlaybackTime(65000), '01:05');
    expect(formatPlaybackTime(3723000), '1:02:03');
  });

  test('搜索历史：去重置顶、上限 12 条、删除、清空、重启仍在', () async {
    final store = await LocalStore.init(dir: tmp.path);
    for (var i = 0; i < 15; i++) {
      store.addSearchHistory('词$i');
    }
    expect(store.searchHistory.length, LocalStore.maxSearchHistory);
    expect(store.searchHistory.first, '词14');
    expect(store.searchHistory.contains('词0'), isFalse);

    // 重复搜索 → 提到最前，不新增条目
    store.addSearchHistory('词10');
    expect(store.searchHistory.first, '词10');
    expect(store.searchHistory.length, LocalStore.maxSearchHistory);
    expect(store.searchHistory.where((e) => e == '词10').length, 1);

    // 空白词忽略
    store.addSearchHistory('   ');
    expect(store.searchHistory.first, '词10');

    await store.flush();
    final reloaded = await LocalStore.init(dir: tmp.path);
    expect(reloaded.searchHistory.first, '词10');

    reloaded.removeSearchHistory('词10');
    expect(reloaded.searchHistory.contains('词10'), isFalse);
    reloaded.clearSearchHistory();
    expect(reloaded.searchHistory, isEmpty);
  });

  test('收藏：切换、最近收藏在前、删除、重启仍在', () async {
    final store = await LocalStore.init(dir: tmp.path);
    expect(store.favorites, isEmpty);
    expect(store.isFavorite('317576'), isFalse);

    expect(
      store.toggleFavorite(
        videoId: '317576',
        title: '奥德赛',
        cover: 'c1',
        meta: '2026 · 美国 · 动作',
      ),
      isTrue,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(
      store.toggleFavorite(videoId: '434542', title: '金潮', cover: 'c2'),
      isTrue,
    );
    expect(store.isFavorite('317576'), isTrue);
    expect(store.favorites.map((e) => e.id).toList(), ['434542', '317576']);
    expect(store.favorites.last.meta, '2026 · 美国 · 动作');

    await store.flush();
    final reloaded = await LocalStore.init(dir: tmp.path);
    expect(reloaded.favorites.length, 2);
    expect(reloaded.isFavorite('434542'), isTrue);
    expect(reloaded.favorites.last.title, '奥德赛');

    // 再点一次 → 取消收藏
    expect(
      reloaded.toggleFavorite(videoId: '317576', title: '奥德赛', cover: 'c1'),
      isFalse,
    );
    expect(reloaded.isFavorite('317576'), isFalse);
    reloaded.removeFavorite('434542');
    expect(reloaded.favorites, isEmpty);
  });

  test('观看历史：按最近观看倒序、删除、清空、重启仍在、上限 100 条', () async {
    final store = await LocalStore.init(dir: tmp.path);
    void add(LocalStore s, String id, String title, int pos) {
      s.savePlayback(
        videoId: id,
        title: title,
        cover: '',
        sourceName: '大陆专用',
        episodeIndex: 0,
        positionMs: pos,
        durationMs: 100000,
      );
    }

    add(store, 'a', '奥德赛', 1000);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    add(store, 'b', '金潮', 2000);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    add(store, 'a', '奥德赛', 3000); // 再看一次 → 提到最前，不新增条目
    expect(store.watchHistory.map((e) => e.videoId).toList(), ['a', 'b']);
    expect(store.watchHistory.first.record.positionMs, 3000);
    expect(store.watchHistory.length, 2);

    store.removeHistory('b');
    expect(store.watchHistory.map((e) => e.videoId).toList(), ['a']);

    await store.flush();
    final reloaded = await LocalStore.init(dir: tmp.path);
    expect(reloaded.watchHistory.length, 1);
    expect(reloaded.watchHistory.first.record.title, '奥德赛');
    expect(reloaded.playbackFor('a')!.positionMs, 3000);

    // 超过 100 条时淘汰最久没看的
    for (var i = 0; i < 105; i++) {
      add(reloaded, 'v$i', '片$i', 1000);
    }
    expect(reloaded.watchHistory.length, LocalStore.maxWatchHistory);
    expect(reloaded.playbackFor('v104'), isNotNull);
    expect(reloaded.playbackFor('v5'), isNotNull);
    expect(reloaded.playbackFor('a'), isNull);
    expect(reloaded.playbackFor('v4'), isNull);

    reloaded.clearHistory();
    expect(reloaded.watchHistory, isEmpty);
    expect(reloaded.favorites, isEmpty, reason: '清空历史不应影响收藏');
  });

  test('线路成功率统计：累计成功/失败、成功率、同档按成功率排序', () async {
    final store = await LocalStore.init(dir: tmp.path);
    expect(store.sourceStat('317576', '4K'), isNull);

    store.markSourceResult('317576', 'A线', true);
    store.markSourceResult('317576', 'A线', true);
    store.markSourceResult('317576', 'A线', false);
    var st = store.sourceStat('317576', 'A线')!;
    expect(st.ok, 2);
    expect(st.fail, 1);
    expect(st.successRate, closeTo(2 / 3, 0.001));
    expect(st.rateLabel, '成功率 67%');
    expect(store.sourceRank('317576', 'A线'), 2); // 播过但最近连续失败

    // 再成功一次：连续失败清零回到最高档，但累计失败次数保留
    store.markSourceResult('317576', 'A线', true);
    st = store.sourceStat('317576', 'A线')!;
    expect(st.ok, 3);
    expect(st.fail, 1);
    expect(st.successRate, closeTo(0.75, 0.001));
    expect(store.sourceRank('317576', 'A线'), 0);

    // B 线也属于「已知可播」，但成功率 2/3 低于 A 线的 3/4 → 排在 A 后面
    store.markSourceResult('317576', 'B线', false);
    store.markSourceResult('317576', 'B线', true);
    store.markSourceResult('317576', 'B线', true);
    final sb = store.sourceStat('317576', 'B线')!;
    expect(sb.ok, 2);
    expect(sb.fail, 1);
    expect(store.rankedSourceIndices('317576', ['B线', 'A线', 'C线']), [1, 0, 2]);
  });
}