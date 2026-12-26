import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import 'app_log.dart';
import 'app_paths.dart';
import 'network_route.dart';

/// 本地持久化（数据目录下 `state.json`，Windows 位于 `<安装目录>\TVKingData\state.json`，
/// Android 位于应用私有目录 `files/state.json`）：
/// - `sources`：每部片每条线路的播放成功/失败记录（用于默认选线与自动换线排序、成功率统计）
/// - `history`：每部片上次播放到的线路 / 集数 / 进度（用于续播、观看历史列表）
/// - `favorites`：收藏的影片（I4）
/// - `searchHistory`：搜索历史（I3）
/// - `settings`：音量、倍速、主题外观（I7：system / light / dark）、
///   站点线路模式（I10：auto / direct / systemProxy）
///
/// 主题外观变化时 `notifyListeners()`，`KekysApp` 监听后立即切换整站主题。
class LocalStore extends ChangeNotifier {
  LocalStore._(this._file, this._data);

  final File _file;
  final Map<String, dynamic> _data;
  Timer? _saveTimer;

  /// 观看历史最多保留的条数（超出后丢掉最久没看的）。
  static const int maxWatchHistory = 100;

  /// [dir] 仅用于测试注入；默认取 [AppPaths.dataDir]。
  static Future<LocalStore> init({String? dir}) async {
    final base = dir ?? AppPaths.dataDir;
    final sep = Platform.pathSeparator;
    final file = dir == null
        ? File(AppPaths.stateFile)
        : File('$base${sep}kekys${sep}state.json');
    Map<String, dynamic> data = <String, dynamic>{};
    try {
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) data = decoded.cast<String, dynamic>();
      }
    } catch (e) {
      AppLog.w('store', '读取状态文件失败，使用空状态: $e');
      data = <String, dynamic>{};
    }
    return LocalStore._(file, data);
  }

  Map<String, dynamic> get _sources =>
      (_data['sources'] ??= <String, dynamic>{}) as Map<String, dynamic>;
  Map<String, dynamic> get _history =>
      (_data['history'] ??= <String, dynamic>{}) as Map<String, dynamic>;
  Map<String, dynamic> get _favorites =>
      (_data['favorites'] ??= <String, dynamic>{}) as Map<String, dynamic>;
  Map<String, dynamic> get _settings =>
      (_data['settings'] ??= <String, dynamic>{}) as Map<String, dynamic>;

  // ---------------------------------------------------------------------------
  // 线路成功/失败记录
  // ---------------------------------------------------------------------------

  void markSourceResult(String videoId, String sourceName, bool ok) {
    final rawVideo = _sources[videoId];
    final videoMap = rawVideo is Map
        ? rawVideo.cast<String, dynamic>()
        : <String, dynamic>{};
    final prev = videoMap[sourceName];
    final stat =
        prev is Map ? prev.cast<String, dynamic>() : <String, dynamic>{};
    final prevOkAt = (stat['okAt'] as num?)?.toInt() ?? 0;
    final prevFail = (stat['fail'] as num?)?.toInt() ?? 0;
    final prevOk = (stat['ok'] as num?)?.toInt() ?? (prevOkAt > 0 ? 1 : 0);
    final prevFailTotal = (stat['failTotal'] as num?)?.toInt() ?? prevFail;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (ok) {
      stat['okAt'] = now;
      stat['fail'] = 0;
      stat['ok'] = prevOk + 1;
      stat['failTotal'] = prevFailTotal;
    } else {
      stat['fail'] = prevFail + 1;
      stat['failTotal'] = prevFailTotal + 1;
      stat['ok'] = prevOk;
      stat['lastFailAt'] = now;
    }
    videoMap[sourceName] = stat;
    _sources[videoId] = videoMap;
    _scheduleSave();
  }

  /// 线路成功率统计：`ok` 累计成功次数，`fail` 累计失败次数。
  /// 从未尝试过返回 null。
  SourceStat? sourceStat(String videoId, String sourceName) {
    final videoMap = _sources[videoId];
    if (videoMap is! Map) return null;
    final stat = videoMap[sourceName];
    if (stat is! Map) return null;
    final okAt = (stat['okAt'] as num?)?.toInt() ?? 0;
    final failNow = (stat['fail'] as num?)?.toInt() ?? 0;
    final ok = (stat['ok'] as num?)?.toInt() ?? (okAt > 0 ? 1 : 0);
    final failTotal = (stat['failTotal'] as num?)?.toInt() ?? failNow;
    if (ok == 0 && failTotal == 0) return null;
    return SourceStat(ok: ok, fail: failTotal);
  }

  /// 线路优先级：0 = 已知可播，1 = 未尝试，2 = 播过但也失败过，3 = 只失败过。
  int sourceRank(String videoId, String sourceName) {
    final videoMap = _sources[videoId];
    if (videoMap is! Map) return 1;
    final stat = videoMap[sourceName];
    if (stat is! Map) return 1;
    final okAt = (stat['okAt'] as num?)?.toInt() ?? 0;
    final fail = (stat['fail'] as num?)?.toInt() ?? 0;
    if (okAt > 0) return fail == 0 ? 0 : 2;
    return fail > 0 ? 3 : 1;
  }

  /// 按优先级返回线路下标（同优先级保持原顺序；同档内成功率高的优先）。
  List<int> rankedSourceIndices(String videoId, List<String> names) {
    final indices = List<int>.generate(names.length, (i) => i);
    indices.sort((a, b) {
      final r = sourceRank(videoId, names[a])
          .compareTo(sourceRank(videoId, names[b]));
      if (r != 0) return r;
      final sa = sourceStat(videoId, names[a])?.successRate ?? -1;
      final sb = sourceStat(videoId, names[b])?.successRate ?? -1;
      if ((sa - sb).abs() > 0.0001) return sb.compareTo(sa);
      return a.compareTo(b);
    });
    return indices;
  }

  // ---------------------------------------------------------------------------
  // 播放进度
  // ---------------------------------------------------------------------------

  PlaybackRecord? playbackFor(String videoId) {
    final raw = _history[videoId];
    if (raw is! Map) return null;
    return PlaybackRecord.fromMap(raw.cast<String, dynamic>());
  }

  void savePlayback({
    required String videoId,
    required String title,
    required String cover,
    required String sourceName,
    required int episodeIndex,
    required int positionMs,
    required int durationMs,
  }) {
    _history[videoId] = <String, dynamic>{
      'title': title,
      'cover': cover,
      'sourceName': sourceName,
      'episodeIndex': episodeIndex,
      'positionMs': positionMs,
      'durationMs': durationMs,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };
    // 观看历史只保留最近 [maxWatchHistory] 条，避免状态文件无限膨胀。
    if (_history.length > maxWatchHistory) {
      int updatedAtOf(String id) {
        final raw = _history[id];
        if (raw is! Map) return 0;
        return (raw['updatedAt'] as num?)?.toInt() ?? 0;
      }

      final keys = _history.keys.toList();
      final order = <String, int>{
        for (var i = 0; i < keys.length; i++) keys[i]: i,
      };
      keys.sort((a, b) {
        final c = updatedAtOf(a).compareTo(updatedAtOf(b));
        // 同一毫秒写入时按插入顺序（先插入的先淘汰），保证结果确定。
        return c != 0 ? c : order[a]!.compareTo(order[b]!);
      });
      final dropCount = _history.length - maxWatchHistory;
      for (final k in keys.take(dropCount)) {
        _history.remove(k);
      }
    }
    _scheduleSave();
  }

  /// 观看历史（按最近观看时间倒序）。
  List<WatchHistoryEntry> get watchHistory {
    final out = <WatchHistoryEntry>[];
    _history.forEach((id, raw) {
      if (raw is Map) {
        out.add(
          WatchHistoryEntry(
            videoId: id,
            record: PlaybackRecord.fromMap(raw.cast<String, dynamic>()),
          ),
        );
      }
    });
    out.sort((a, b) => b.record.updatedAt.compareTo(a.record.updatedAt));
    return out;
  }

  void removeHistory(String videoId) {
    if (_history.remove(videoId) != null) _scheduleSave();
  }

  void clearHistory() {
    if (_history.isEmpty) return;
    _history.clear();
    _scheduleSave();
  }

  // ---------------------------------------------------------------------------
  // 收藏（I4，最近收藏在最前）
  // ---------------------------------------------------------------------------

  List<FavoriteItem> get favorites {
    final out = <FavoriteItem>[];
    _favorites.forEach((id, raw) {
      if (raw is Map) {
        out.add(FavoriteItem.fromMap(id, raw.cast<String, dynamic>()));
      }
    });
    out.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return out;
  }

  bool isFavorite(String videoId) => _favorites.containsKey(videoId);

  /// 切换收藏状态，返回切换后的状态（true = 已收藏）。
  bool toggleFavorite({
    required String videoId,
    required String title,
    required String cover,
    String meta = '',
  }) {
    final existed = _favorites.remove(videoId) != null;
    if (!existed) {
      _favorites[videoId] = <String, dynamic>{
        'title': title,
        'cover': cover,
        'meta': meta,
        'addedAt': DateTime.now().millisecondsSinceEpoch,
      };
    }
    _scheduleSave();
    return !existed;
  }

  void removeFavorite(String videoId) {
    if (_favorites.remove(videoId) != null) _scheduleSave();
  }

  // ---------------------------------------------------------------------------
  // 搜索历史（最多 12 条，最近搜索在最前）
  // ---------------------------------------------------------------------------

  static const int maxSearchHistory = 12;

  List<String> get searchHistory {
    final raw = _data['searchHistory'];
    if (raw is! List) return const [];
    return raw.whereType<String>().toList(growable: false);
  }

  void addSearchHistory(String keyword) {
    final kw = keyword.trim();
    if (kw.isEmpty) return;
    final list = <String>[kw, ...searchHistory.where((e) => e != kw)];
    if (list.length > maxSearchHistory) list.removeRange(maxSearchHistory, list.length);
    _data['searchHistory'] = list;
    _scheduleSave();
  }

  void removeSearchHistory(String keyword) {
    final list = searchHistory.where((e) => e != keyword).toList();
    _data['searchHistory'] = list;
    _scheduleSave();
  }

  void clearSearchHistory() {
    _data.remove('searchHistory');
    _scheduleSave();
  }

  // ---------------------------------------------------------------------------
  // 设置
  // ---------------------------------------------------------------------------

  double get rate => (_settings['rate'] as num?)?.toDouble() ?? 1.0;

  void setRate(double value) {
    if ((rate - value).abs() < 0.001) return;
    _settings['rate'] = value;
    _scheduleSave();
  }

  double get volume => (_settings['volume'] as num?)?.toDouble() ?? 100.0;

  void setVolume(double value) {
    if ((volume - value).abs() < 0.5) return;
    _settings['volume'] = value;
    _scheduleSave();
  }

  // ---------------------------------------------------------------------------
  // 主题外观（I7）：'system' 跟随系统 / 'light' 浅色 / 'dark' 深色
  // ---------------------------------------------------------------------------

  static const String themeSystem = 'system';
  static const String themeLight = 'light';
  static const String themeDark = 'dark';

  String get themeMode {
    final raw = _settings['themeMode'];
    if (raw == themeLight || raw == themeDark) return raw as String;
    return themeSystem;
  }

  /// 设置外观主题并立即通知界面切换；非法值会被忽略。
  void setThemeMode(String mode) {
    if (mode != themeSystem && mode != themeLight && mode != themeDark) {
      return;
    }
    if (themeMode == mode) return;
    _settings['themeMode'] = mode;
    _scheduleSave();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 站点线路模式（I10）：auto 智能 / direct 始终直连 / systemProxy 系统代理优先
  // ---------------------------------------------------------------------------

  SiteRouteMode get siteRouteMode =>
      SiteRouteModeLabels.parse(_settings['siteRouteMode'] as String?);

  /// 设置站点线路模式；下次站点请求开始生效（不重建整个应用）。
  void setSiteRouteMode(SiteRouteMode mode) {
    if (siteRouteMode == mode) return;
    _settings['siteRouteMode'] = mode.name;
    _scheduleSave();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 落盘
  // ---------------------------------------------------------------------------

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      _write();
    });
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await _write();
  }

  Future<void> _write() async {
    try {
      await _file.parent.create(recursive: true);
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(jsonEncode(_data), flush: true);
      if (await _file.exists()) await _file.delete();
      await tmp.rename(_file.path);
    } catch (e) {
      // 写盘失败不影响播放，内存数据仍然有效。
      AppLog.e('store', '写入状态文件失败: $e');
    }
  }
}

/// 把毫秒数格式化为 `mm:ss`（超过 1 小时为 `h:mm:ss`）。
String formatPlaybackTime(int ms) {
  final total = ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

class PlaybackRecord {
  final String title;
  final String cover;
  final String sourceName;
  final int episodeIndex;
  final int positionMs;
  final int durationMs;
  final int updatedAt;

  const PlaybackRecord({
    required this.title,
    required this.cover,
    required this.sourceName,
    required this.episodeIndex,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
  });

  factory PlaybackRecord.fromMap(Map<String, dynamic> m) {
    return PlaybackRecord(
      title: (m['title'] ?? '') as String,
      cover: (m['cover'] ?? '') as String,
      sourceName: (m['sourceName'] ?? '') as String,
      episodeIndex: (m['episodeIndex'] as num?)?.toInt() ?? 0,
      positionMs: (m['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
      updatedAt: (m['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 观看历史里的一条：影片 id + 上次播放记录。
class WatchHistoryEntry {
  final String videoId;
  final PlaybackRecord record;

  const WatchHistoryEntry({required this.videoId, required this.record});
}

/// 收藏的一部影片。
class FavoriteItem {
  final String id;
  final String title;
  final String cover;
  final String meta;
  final int addedAt;

  const FavoriteItem({
    required this.id,
    required this.title,
    required this.cover,
    required this.meta,
    required this.addedAt,
  });

  factory FavoriteItem.fromMap(String id, Map<String, dynamic> m) {
    return FavoriteItem(
      id: id,
      title: (m['title'] ?? '') as String,
      cover: (m['cover'] ?? '') as String,
      meta: (m['meta'] ?? '') as String,
      addedAt: (m['addedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 某条线路的累计播放统计。
class SourceStat {
  final int ok;
  final int fail;

  const SourceStat({required this.ok, required this.fail});

  int get total => ok + fail;

  /// 成功率 0~1；从未尝试返回 null。
  double? get successRate => total == 0 ? null : ok / total;

  /// 形如「成功率 67%」。
  String get rateLabel {
    final r = successRate;
    if (r == null) return '暂无记录';
    return '成功率 ${(r * 100).round()}%';
  }
}