import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/app_log.dart';
import '../core/local_store.dart';
import '../core/models.dart';
import '../data/site_repository.dart';
import 'theme.dart';
import 'widgets/common.dart';

/// 播放页：负责「线路自动换线 + 连播 + 倍速/音量记忆 + 断点续播 + 页内换线路/换集」。
///
/// 播放页固定使用深色色板（覆盖在视频上的控制层不随系统深浅色变化）。
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.repo,
    required this.store,
    required this.detail,
    required this.initialSourceIndex,
    required this.initialEpisodeIndex,
  });

  final SiteRepository repo;
  final LocalStore store;
  final VideoDetail detail;
  final int initialSourceIndex;
  final int initialEpisodeIndex;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  static const List<double> _speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
  static const KekysPalette _p = kPlayerPalette;

  Player? _player;
  VideoController? _controller;
  final List<StreamSubscription<dynamic>> _subs = [];

  int _sourceIndex = 0;
  int _episodeIndex = 0;

  /// 本次「播放会话」里已经试过的线路，key 为 `线路下标:请求的集下标`，避免重复试同一条。
  final Set<String> _tried = <String>{};

  /// 每次尝试递增；异步回调发现 token 过期就说明已被新的操作覆盖。
  int _session = 0;

  bool _loading = true;
  String _status = '正在解析播放地址…';
  String? _fatalError;
  String? _playerError;
  String? _url;
  double _speed = 1.0;
  double _volume = 100.0;
  double _lastNonZeroVolume = 100.0;
  Duration _duration = Duration.zero;
  DateTime _lastProgressSave = DateTime.fromMillisecondsSinceEpoch(0);

  PlaySource get _source => widget.detail.sources[_sourceIndex];
  Episode get _episode => _source.episodes[_episodeIndex];

  @override
  void initState() {
    super.initState();
    _speed = widget.store.rate;
    _volume = widget.store.volume;
    if (_volume > 1) _lastNonZeroVolume = _volume;
    HardwareKeyboard.instance.addHandler(_handleKey);
    _attempt(widget.initialSourceIndex, widget.initialEpisodeIndex);
  }

  @override
  void dispose() {
    _session++;
    HardwareKeyboard.instance.removeHandler(_handleKey);
    for (final sub in _subs) {
      sub.cancel();
    }
    _player?.dispose();
    unawaited(widget.store.flush());
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // 播放器创建与事件订阅
  // ---------------------------------------------------------------------------

  Player _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = Player();
    _player = player;
    _controller = VideoController(player);
    final store = widget.store;
    player.setVolume(store.volume);
    player.setRate(store.rate);
    _subs.add(player.stream.error.listen((message) {
      AppLog.e('player', '播放器错误：$message');
      if (!mounted) return;
      setState(() => _playerError = message);
    }));
    // 注意：这里只同步 UI 状态，不回写 store。新 Player 创建时流里会先冒出默认值
    // （音量 100 / 倍速 1.0），回写会把上次记住的设置冲掉；用户操作处已经自己写 store。
    _subs.add(player.stream.volume.listen((v) {
      if (mounted && (v - _volume).abs() > 0.01) {
        setState(() => _volume = v);
      }
    }));
    _subs.add(player.stream.rate.listen((rate) {
      if (mounted && (rate - _speed).abs() > 0.001) {
        setState(() => _speed = rate);
      }
    }));
    _subs.add(player.stream.duration.listen((d) {
      _duration = d;
    }));
    _subs.add(player.stream.position.listen(_onPosition));
    _subs.add(player.stream.completed.listen((done) {
      if (done) _onCompleted();
    }));
    return player;
  }

  void _onPosition(Duration p) {
    if (_loading || !mounted || p <= Duration.zero) return;
    final now = DateTime.now();
    if (now.difference(_lastProgressSave).inSeconds < 3) return;
    _lastProgressSave = now;
    final detail = widget.detail;
    widget.store.savePlayback(
      videoId: detail.id,
      title: detail.title,
      cover: detail.cover,
      sourceName: _source.name,
      episodeIndex: _episodeIndex,
      positionMs: p.inMilliseconds,
      durationMs: _duration.inMilliseconds,
    );
  }

  void _onCompleted() {
    if (_loading || _fatalError != null) return;
    final next = _episodeIndex + 1;
    if (next < _source.episodes.length) {
      _attempt(_sourceIndex, next, resetTried: true);
    }
  }

  // ---------------------------------------------------------------------------
  // 起播 / 自动换线
  // ---------------------------------------------------------------------------

  Future<void> _attempt(
    int sourceIndex,
    int episodeIndex, {
    bool resetTried = false,
  }) async {
    final detail = widget.detail;
    final sources = detail.sources;
    if (sources.isEmpty) return;
    if (resetTried) _tried.clear();
    sourceIndex = sourceIndex.clamp(0, sources.length - 1);
    final wanted = episodeIndex;
    _tried.add('$sourceIndex:$wanted');

    final session = ++_session;
    final source = sources[sourceIndex];
    final episodes = source.episodes;
    if (episodes.isEmpty) {
      _fallbackOrFail(session, wanted, '「${source.name}」没有可播放的剧集');
      return;
    }
    final eIdx = episodeIndex.clamp(0, episodes.length - 1);
    final episode = episodes[eIdx];
    final prevRecord = widget.store.playbackFor(detail.id);

    setState(() {
      _sourceIndex = sourceIndex;
      _episodeIndex = eIdx;
      _loading = true;
      _fatalError = null;
      _playerError = null;
      _url = null;
      _status = '正在解析播放地址（${source.name} · ${episode.title}）…';
    });

    String? url;
    try {
      url = await widget.repo.resolvePlayUrl(episode.playPath);
    } catch (_) {
      url = null;
    }
    if (!mounted || session != _session) return;

    if (url == null) {
      AppLog.w('player', '${detail.title} ·「${source.name}」· ${episode.title} 没有可用播放地址，自动换线');
      widget.store.markSourceResult(detail.id, source.name, false);
      _fallbackOrFail(
        session,
        wanted,
        '「${source.name}」没有可用播放地址（可能是 APP 专属线路或已失效）',
      );
      return;
    }

    setState(() {
      _url = url;
      _status = '正在起播：${source.name} · ${episode.title}…';
    });

    final player = _ensurePlayer();
    // 停掉上一条线路的播放，避免旧的 position 事件干扰「是否已出画面」的判断。
    try {
      await player.stop().timeout(const Duration(seconds: 3), onTimeout: () {});
    } catch (_) {}
    if (!mounted || session != _session) return;

    final started = Completer<bool>();
    final posSub = player.stream.position.listen((p) {
      if (p > Duration.zero && !started.isCompleted) started.complete(true);
    });
    bool ok;
    try {
      unawaited(player.open(Media(url), play: true).catchError((Object _) {}));
      ok = await started.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => false,
      );
    } catch (_) {
      ok = false;
    } finally {
      await posSub.cancel();
    }
    if (!mounted || session != _session) return;

    if (!ok) {
      AppLog.w('player', '${detail.title} ·「${source.name}」· ${episode.title} 15 秒内无画面，自动换线');
      widget.store.markSourceResult(detail.id, source.name, false);
      _fallbackOrFail(session, wanted, '「${source.name}」15 秒内没有画面，可能已失效');
      return;
    }

    // 起播成功：记住这条线路；先把进度记为 0（新的一场播放），再按需续播。
    AppLog.i('player', '起播成功：${detail.title} ·「${source.name}」· ${episode.title}');
    widget.store.markSourceResult(detail.id, source.name, true);
    widget.store.savePlayback(
      videoId: detail.id,
      title: detail.title,
      cover: detail.cover,
      sourceName: source.name,
      episodeIndex: eIdx,
      positionMs: 0,
      durationMs: 0,
    );
    _lastProgressSave = DateTime.fromMillisecondsSinceEpoch(0);
    setState(() {
      _loading = false;
      _playerError = null;
    });
    await _maybeResume(player, source, eIdx, prevRecord, session);
  }

  Future<void> _maybeResume(
    Player player,
    PlaySource source,
    int episodeIndex,
    PlaybackRecord? rec,
    int session,
  ) async {
    if (rec == null) return;
    if (rec.sourceName != source.name || rec.episodeIndex != episodeIndex) {
      return;
    }
    final pos = rec.positionMs;
    if (pos < 15000) return;
    if (rec.durationMs > 0 && pos > rec.durationMs - 15000) return;
    await player.seek(Duration(milliseconds: pos));
    if (!mounted || session != _session) return;
    final label = formatPlaybackTime(pos);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已从上次位置 $label 继续播放'),
          duration: const Duration(seconds: 6),
          // material_ui 里带 action 的 SnackBar 默认常驻（persist = action != null），这里要自动消失
          persist: false,
          action: SnackBarAction(
            label: '从头播放',
            onPressed: () {
              _player?.seek(Duration.zero);
            },
          ),
        ),
      );
  }

  /// 当前线路失败：按本地记忆的优先级挑一条没试过的线路，同集继续；全部试完则报错。
  void _fallbackOrFail(int session, int wantedEpisode, String reason) {
    if (!mounted || session != _session) return;
    final detail = widget.detail;
    final names = [for (final s in detail.sources) s.name];
    final order = widget.store.rankedSourceIndices(detail.id, names);
    int? next;
    for (final i in order) {
      if (_tried.contains('$i:$wantedEpisode')) continue;
      next = i;
      break;
    }
    if (next == null) {
      _tried.clear();
      AppLog.e(
        'player',
        '所有线路起播失败：$reason（共尝试 ${detail.sources.length} 条线路）',
      );
      setState(() {
        _loading = false;
        _url = null;
        _fatalError =
            '所有线路都没能起播：$reason。\n已尝试 ${detail.sources.length} 条线路，可以点「重试」再试一次，或返回稍后再看。';
      });
      return;
    }
    final nextIndex = next;
    final nextName = detail.sources[nextIndex].name;
    AppLog.w('player', '$reason → 自动换线到「$nextName」');
    setState(() {
      _loading = true;
      _status = '$reason，自动换线到「$nextName」…';
    });
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (!mounted || session != _session) return;
      _attempt(nextIndex, wantedEpisode);
    });
  }

  void _switchTo(int sourceIndex, int episodeIndex) {
    AppLog.i('player', '手动切换 → 线路 $sourceIndex · 集 $episodeIndex');
    _attempt(sourceIndex, episodeIndex, resetTried: true);
  }

  void _cycleSpeed() {
    final idx = _speeds.indexWhere((s) => (s - _speed).abs() < 0.01);
    final next = _speeds[(idx + 1) % _speeds.length];
    _player?.setRate(next);
    widget.store.setRate(next);
    setState(() => _speed = next);
  }

  String _speedLabel(double v) {
    return v == v.roundToDouble()
        ? '${v.toStringAsFixed(1)}x'
        : '${v}x';
  }

  void _setVolume(double value) {
    final v = value.clamp(0.0, 100.0);
    if (v > 1) _lastNonZeroVolume = v;
    _player?.setVolume(v);
    widget.store.setVolume(v);
    setState(() => _volume = v);
  }

  void _toggleMute() {
    if (_volume > 0.5) {
      _lastNonZeroVolume = _volume;
      _player?.setVolume(0);
      widget.store.setVolume(0);
      setState(() => _volume = 0);
    } else {
      _setVolume(_lastNonZeroVolume > 1 ? _lastNonZeroVolume : 100);
    }
  }

  // ---------------------------------------------------------------------------
  // 键盘快捷键（桌面端）：空格 播放/暂停，←/→ 快退/快进 10 秒，
  // ↑/↓ 音量 ±5，M 静音，N 下一集。
  // ---------------------------------------------------------------------------

  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final player = _player;
    if (_loading || _fatalError != null || player == null) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      player.playOrPause();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      final target = player.state.position - const Duration(seconds: 10);
      player.seek(target < Duration.zero ? Duration.zero : target);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      var target = player.state.position + const Duration(seconds: 10);
      var total = player.state.duration;
      if (total > Duration.zero && target > total) target = total;
      player.seek(target);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _setVolume(_volume + 5);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _setVolume(_volume - 5);
      return true;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return true;
    }
    if (key == LogicalKeyboardKey.keyN) {
      if (_episodeIndex + 1 < _source.episodes.length) {
        _switchTo(_sourceIndex, _episodeIndex + 1);
      }
      return true;
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // 页内换线路 / 选集面板
  // ---------------------------------------------------------------------------

  void _openPicker() {
    final detail = widget.detail;
    final compact = isCompactWidth(context);
    final maxHeight = MediaQuery.sizeOf(context).height * (compact ? 0.72 : 0.8);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _p.surface,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (sheetCtx) {
        return Theme(
          data: KekysTheme.build(palette: _p, compact: compact),
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                child: Builder(
                  builder: (ctx) {
                    final t = ctx.t;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('播放线路（${detail.sources.length} 条）', style: t.titleSmall),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var i = 0; i < detail.sources.length; i++)
                              _PickerChip(
                                label: detail.sources[i].subtitle.isNotEmpty
                                    ? '${detail.sources[i].name}  ${detail.sources[i].subtitle}'
                                    : detail.sources[i].name,
                                selected: i == _sourceIndex,
                                onTap: () {
                                  Navigator.of(sheetCtx).pop();
                                  _switchTo(i, _episodeIndex);
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Text(
                          '选集 · ${_source.name}（共 ${_source.episodes.length} 集）',
                          style: t.titleSmall,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var i = 0; i < _source.episodes.length; i++)
                              _PickerChip(
                                label: _source.episodes[i].title,
                                selected: i == _episodeIndex,
                                onTap: () {
                                  Navigator.of(sheetCtx).pop();
                                  _switchTo(_sourceIndex, i);
                                },
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final compact = isCompactWidth(context);
    return Theme(
      data: KekysTheme.build(palette: _p, compact: compact),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              _buildTopBar(compact),
              Expanded(child: _buildContent()),
              if (!compact &&
                  _url != null &&
                  _fatalError == null &&
                  !_loading)
                _buildUrlBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(bool compact) {
    if (compact) return _buildCompactTopBar();
    return _buildWideTopBar();
  }

  Widget _buildCompactTopBar() {
    final canNext =
        !_loading &&
        _fatalError == null &&
        _episodeIndex + 1 < _source.episodes.length;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      color: _p.bg,
      padding: const EdgeInsets.only(right: 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.detail.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFF5F7FA),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_source.name} · ${_episode.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFFC3CAD5),
                  ),
                ),
              ],
            ),
          ),
          if (canNext)
            IconButton(
              tooltip: '下一集',
              icon: const Icon(Icons.skip_next_rounded, size: 22),
              onPressed: () => _switchTo(_sourceIndex, _episodeIndex + 1),
            ),
          TextButton(
            onPressed: _cycleSpeed,
            style: TextButton.styleFrom(
              foregroundColor: _p.textPrimary,
              minimumSize: const Size(54, 44),
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            child: Text(
              _speedLabel(_speed),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            tooltip: '换线路 / 选集',
            icon: const Icon(Icons.swap_horiz_rounded, size: 22),
            onPressed: _openPicker,
          ),
        ],
      ),
    );
  }

  Widget _buildWideTopBar() {
    return Container(
      constraints: const BoxConstraints(minHeight: 54),
      color: _p.bg,
      padding: const EdgeInsets.only(right: 14),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.detail.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFF5F7FA),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_source.name} · ${_episode.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFC3CAD5),
                  ),
                ),
              ],
            ),
          ),
          if (!_loading &&
              _fatalError == null &&
              _episodeIndex + 1 < _source.episodes.length)
            TextButton(
              onPressed: () => _switchTo(_sourceIndex, _episodeIndex + 1),
              child: const Text('下一集'),
            ),
          TextButton(
            onPressed: _cycleSpeed,
            style: TextButton.styleFrom(foregroundColor: _p.textPrimary),
            child: Text(
              _speedLabel(_speed),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 2),
          IconButton(
            tooltip: _volume > 0.5 ? '静音' : '取消静音',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            icon: Icon(
              _volume <= 0.5
                  ? Icons.volume_off_rounded
                  : (_volume < 50
                        ? Icons.volume_down_rounded
                        : Icons.volume_up_rounded),
              size: 20,
            ),
            onPressed: _toggleMute,
          ),
          SizedBox(
            width: 96,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              ),
              child: Slider(
                value: _volume.clamp(0.0, 100.0),
                max: 100,
                activeColor: _p.accent,
                inactiveColor: _p.progressTrack,
                onChanged: _loading ? null : _setVolume,
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton.icon(
            onPressed: _openPicker,
            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: const Text('换线路 / 选集'),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    if (_fatalError != null) {
      return ErrorView(
        message: _fatalError!,
        onRetry: () => _attempt(_sourceIndex, _episodeIndex, resetTried: true),
        extra: OutlinedButton.icon(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_rounded, size: 18),
          label: const Text('返回换线路'),
        ),
      );
    }
    if (_loading) {
      return LoadingView(text: _status);
    }
    final controller = _controller;
    if (controller == null) {
      return const LoadingView(text: '正在启动播放器…');
    }
    return Stack(
      children: [
        Positioned.fill(
          child: Video(
            controller: controller,
            controls: MaterialVideoControls,
          ),
        ),
        if (_playerError != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.82),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFFFF8F8F).withValues(alpha: 0.6),
                ),
              ),
              child: Text(
                '播放器提示：$_playerError',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFFFFB4B4),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildUrlBar() {
    return Container(
      color: _p.bg,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      width: double.infinity,
      child: Row(
        children: [
          const Text(
            'm3u8',
            style: TextStyle(fontSize: 11.5, color: Color(0xFF9AA3B2)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              _url!,
              maxLines: 1,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFC3CAD5)),
            ),
          ),
          const SizedBox(width: 16),
          const Text(
            '空格 播放/暂停 · ←/→ 10秒 · ↑/↓ 音量 · M 静音 · N 下一集',
            style: TextStyle(fontSize: 11.5, color: Color(0xFF9AA3B2)),
          ),
        ],
      ),
    );
  }
}

class _PickerChip extends StatelessWidget {
  const _PickerChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 44 : 36),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? c.accent : c.surfaceRaised,
            borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
            border: Border.all(color: selected ? c.accent : c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(Icons.check_rounded, size: 16, color: c.onAccent),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: t.labelMedium?.copyWith(
                  fontSize: compact ? 14 : 13.5,
                  fontWeight: FontWeight.w500,
                  color: selected ? c.onAccent : c.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}