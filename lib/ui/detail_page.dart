import 'package:material_ui/material_ui.dart';

import '../core/app_log.dart';
import '../core/local_store.dart';
import '../core/models.dart';
import '../data/site_repository.dart';
import 'player_page.dart';
import 'widgets/common.dart';

class DetailPage extends StatefulWidget {
  const DetailPage({
    super.key,
    required this.repo,
    required this.store,
    required this.videoId,
    this.fallbackTitle = '',
    this.autoResume = false,
  });

  final SiteRepository repo;
  final LocalStore store;
  final String videoId;
  final String fallbackTitle;

  /// 为 true 且本地有可续播记录时，详情加载完直接跳到播放页续播（我的片库 →「继续观看」）。
  final bool autoResume;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  VideoDetail? _detail;
  bool _loading = true;
  String? _error;
  int _sourceIndex = 0;
  bool _autoPicking = false;
  bool _userSelected = false;
  int _pickToken = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pickToken++;
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _autoPicking = false;
    });
    try {
      final detail = await widget.repo.fetchDetail(widget.videoId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _sourceIndex = 0;
        _userSelected = false;
        _loading = false;
      });
      if (widget.autoResume) {
        final resume = _resumeInfo(detail);
        final srcIdx = resume == null
            ? -1
            : detail.sources.indexWhere((s) => s.name == resume.rec.sourceName);
        if (resume != null && srcIdx >= 0) {
          _pickToken++;
          _userSelected = true;
          setState(() => _sourceIndex = srcIdx);
          await _openPlayer(srcIdx, resume.rec.episodeIndex);
          return;
        }
      }
      _autoPickSource();
    } catch (e) {
      AppLog.e('detail', '加载详情 ${widget.videoId} 失败: $e');
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// 按本地记忆的线路优先级，从前往后探测「第一条能拿到 playUrl 的线路」并默认选中。
  Future<void> _autoPickSource() async {
    final detail = _detail;
    if (detail == null || detail.sources.isEmpty) return;
    final token = ++_pickToken;
    setState(() => _autoPicking = true);
    final names = [for (final s in detail.sources) s.name];
    final order = widget.store.rankedSourceIndices(detail.id, names);
    var picked = false;
    for (final i in order.take(6)) {
      final source = detail.sources[i];
      if (source.episodes.isEmpty) continue;
      String? url;
      try {
        url = await widget.repo.resolvePlayUrl(source.episodes.first.playPath);
      } catch (_) {
        url = null;
      }
      if (!mounted || token != _pickToken || _userSelected) return;
      if (url != null) {
        AppLog.i('detail', '自动选线 ${detail.id}「${source.name}」可用 → 选中');
        widget.store.markSourceResult(detail.id, source.name, true);
        setState(() {
          _sourceIndex = i;
          _autoPicking = false;
        });
        picked = true;
        break;
      }
      AppLog.w('detail', '自动选线 ${detail.id}「${source.name}」不可用（无播放地址）');
      widget.store.markSourceResult(detail.id, source.name, false);
    }
    if (!picked && mounted && token == _pickToken && !_userSelected) {
      setState(() => _autoPicking = false);
    }
  }

  void _selectSource(int index) {
    final detail = _detail;
    if (detail == null) return;
    _pickToken++;
    _userSelected = true;
    setState(() {
      _sourceIndex = index.clamp(0, detail.sources.length - 1);
      _autoPicking = false;
    });
  }

  Future<void> _openPlayer(int sourceIndex, int episodeIndex) async {
    final detail = _detail;
    if (detail == null) return;
    _pickToken++;
    _userSelected = true;
    if (_autoPicking) setState(() => _autoPicking = false);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerPage(
          repo: widget.repo,
          store: widget.store,
          detail: detail,
          initialSourceIndex: sourceIndex,
          initialEpisodeIndex: episodeIndex,
        ),
      ),
    );
    if (!mounted) return;
    // 从播放页返回：刷新「继续观看」横幅，并按最新的线路记忆重选默认线路
    // （播放页里可能发生了自动换线，记忆已更新）。
    _userSelected = false;
    _autoPickSource();
  }

  void _toggleFavorite() {
    final d = _detail;
    if (d == null) return;
    final added = widget.store.toggleFavorite(
      videoId: d.id,
      title: d.title,
      cover: d.cover,
      meta: d.tags.take(3).join(' · '),
    );
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(added ? '已加入收藏' : '已取消收藏'),
          duration: const Duration(seconds: 2),
          persist: false,
        ),
      );
  }

  String _sourceStatText(String videoId, String name) {
    final s = widget.store.sourceStat(videoId, name);
    if (s == null) return '线路「$name」暂无播放记录';
    return '线路「$name」成功 ${s.ok} 次 · 失败 ${s.fail} 次 · ${s.rateLabel}';
  }

  ({PlaybackRecord rec, String episodeTitle})? _resumeInfo(VideoDetail d) {
    final rec = widget.store.playbackFor(d.id);
    if (rec == null || rec.positionMs < 10000) return null;
    if (rec.durationMs > 0 && rec.positionMs > rec.durationMs - 10000) {
      return null;
    }
    final srcIdx = d.sources.indexWhere((s) => s.name == rec.sourceName);
    if (srcIdx < 0) return null;
    final eps = d.sources[srcIdx].episodes;
    if (rec.episodeIndex < 0 || rec.episodeIndex >= eps.length) return null;
    return (rec: rec, episodeTitle: eps[rec.episodeIndex].title);
  }

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFFFB020);
    final title = _detail?.title ?? widget.fallbackTitle;
    final fav = _detail != null && widget.store.isFavorite(_detail!.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (_detail != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton.icon(
                onPressed: _toggleFavorite,
                icon: Icon(
                  fav
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 18,
                  color: fav ? accent : null,
                ),
                label: Text(fav ? '已收藏' : '收藏'),
              ),
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const LoadingView(text: '正在加载影片详情…');
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final d = _detail!;
    final sources = d.sources;
    if (sources.isEmpty) {
      return const EmptyView(text: '该影片暂无可用播放线路');
    }
    final idx = _sourceIndex.clamp(0, sources.length - 1);
    final current = sources[idx];
    final resume = _resumeInfo(d);

    return Scrollbar(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 6, 28, 36),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 210,
                    height: 315,
                    child: PosterImage(url: d.cover),
                  ),
                ),
                const SizedBox(width: 26),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.title,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (d.tags.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [for (final t in d.tags) _TagChip(text: t)],
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (d.director.isNotEmpty)
                        _InfoLine(label: '导演', value: d.director),
                      if (d.actors.isNotEmpty)
                        _InfoLine(label: '演员', value: d.actors),
                      if (d.description.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          d.description,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.65,
                            color: Colors.white.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (resume != null) ...[
              const SizedBox(height: 22),
              _ResumeBanner(
                record: resume.rec,
                episodeTitle: resume.episodeTitle,
                onContinue: () {
                  final srcIdx = sources
                      .indexWhere((s) => s.name == resume.rec.sourceName);
                  if (srcIdx < 0) return;
                  _selectSource(srcIdx);
                  _openPlayer(srcIdx, resume.rec.episodeIndex);
                },
              ),
            ],
            const SizedBox(height: 28),
            _SectionTitle(
              title: '播放线路',
              trailing: _autoPicking
                  ? '${sources.length} 条 · 正在检测可用线路…'
                  : '${sources.length} 条',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < sources.length; i++)
                  _SourceChip(
                    source: sources[i],
                    selected: i == idx,
                    statText: _sourceStatText(d.id, sources[i].name),
                    onTap: () => _selectSource(i),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            _SectionTitle(
              title: '选集',
              trailing: '${current.episodes.length} 集 · ${current.name}',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < current.episodes.length; i++)
                  _EpisodeChip(
                    episode: current.episodes[i],
                    onTap: () => _openPlayer(idx, i),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ResumeBanner extends StatelessWidget {
  const _ResumeBanner({
    required this.record,
    required this.episodeTitle,
    required this.onContinue,
  });

  final PlaybackRecord record;
  final String episodeTitle;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFFFB020);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1E26),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF2A2F3A)),
      ),
      child: Row(
        children: [
          const Icon(Icons.history_rounded, size: 20, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '上次看到：${record.sourceName} · $episodeTitle · '
              '${formatPlaybackTime(record.positionMs)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            onPressed: onContinue,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            icon: const Icon(Icons.play_arrow_rounded, size: 18),
            label: const Text('继续观看'),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.trailing});

  final String title;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 10),
        Text(
          trailing,
          style: TextStyle(
            fontSize: 12.5,
            color: Colors.white.withValues(alpha: 0.45),
          ),
        ),
      ],
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1E26),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF2A2F3A)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          color: Colors.white.withValues(alpha: 0.78),
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 46,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                color: Colors.white.withValues(alpha: 0.4),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: Colors.white.withValues(alpha: 0.82),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({
    required this.source,
    required this.selected,
    required this.statText,
    required this.onTap,
  });

  final PlaySource source;
  final bool selected;
  final String statText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFFFB020);
    return Tooltip(
      message: statText,
      waitDuration: const Duration(milliseconds: 350),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? accent : const Color(0xFF1A1E26),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? accent : const Color(0xFF2A2F3A),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                source.name,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: selected ? Colors.black : Colors.white,
                ),
              ),
              if (source.subtitle.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  source.subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: selected
                        ? Colors.black.withValues(alpha: 0.6)
                        : Colors.white.withValues(alpha: 0.4),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EpisodeChip extends StatelessWidget {
  const _EpisodeChip({required this.episode, required this.onTap});

  final Episode episode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1E26),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF2A2F3A)),
        ),
        child: Text(
          episode.title,
          style: const TextStyle(fontSize: 13.5, color: Colors.white),
        ),
      ),
    );
  }
}