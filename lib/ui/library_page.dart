import 'package:material_ui/material_ui.dart';

import '../core/local_store.dart';
import '../core/models.dart';
import '../data/site_repository.dart';
import 'detail_page.dart';
import 'widgets/common.dart';

/// 我的片库（I4）：收藏 + 观看历史，数据全部来自本地 `state.json`，不联网。
class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.repo,
    required this.store,
    this.initialTab = 0,
  });

  final SiteRepository repo;
  final LocalStore store;

  /// 0 = 收藏，1 = 观看历史。
  final int initialTab;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  late int _tab = widget.initialTab.clamp(0, 1);

  Future<void> _openDetail(
    String videoId, {
    String fallbackTitle = '',
    bool autoResume = false,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetailPage(
          repo: widget.repo,
          store: widget.store,
          videoId: videoId,
          fallbackTitle: fallbackTitle,
          autoResume: autoResume,
        ),
      ),
    );
    // 返回后刷新：详情页里可能改了收藏，或者看完后进度变了。
    if (mounted) setState(() {});
  }

  Future<void> _confirmClearHistory() async {
    final total = widget.store.watchHistory.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空观看历史'),
        content: Text('将删除全部 $total 条观看记录与播放进度（收藏不受影响），此操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() => widget.store.clearHistory());
    }
  }

  @override
  Widget build(BuildContext context) {
    final favCount = widget.store.favorites.length;
    final hisCount = widget.store.watchHistory.length;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(favCount, hisCount),
            const Divider(height: 1),
            Expanded(child: _tab == 0 ? _buildFavorites() : _buildHistory()),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(int favCount, int hisCount) {
    const accent = Color(0xFFFFB020);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.video_library_rounded, color: accent, size: 20),
          const SizedBox(width: 8),
          const Text(
            '我的片库',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 22),
          _TabPill(
            label: '收藏 $favCount',
            selected: _tab == 0,
            onTap: () => setState(() => _tab = 0),
          ),
          const SizedBox(width: 8),
          _TabPill(
            label: '观看历史 $hisCount',
            selected: _tab == 1,
            onTap: () => setState(() => _tab = 1),
          ),
          const Spacer(),
          if (_tab == 1 && hisCount > 0)
            TextButton.icon(
              onPressed: _confirmClearHistory,
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: const Text('清空历史'),
            ),
        ],
      ),
    );
  }

  Widget _buildFavorites() {
    final favs = widget.store.favorites;
    if (favs.isEmpty) {
      return const EmptyView(text: '还没有收藏的影片\n在影片详情页点右上角「收藏」即可加入');
    }
    return Scrollbar(
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 176,
          childAspectRatio: 0.56,
          crossAxisSpacing: 16,
          mainAxisSpacing: 18,
        ),
        itemCount: favs.length,
        itemBuilder: (context, index) {
          final f = favs[index];
          return Stack(
            children: [
              VideoCardTile(
                card: VideoCard(
                  id: f.id,
                  title: f.title,
                  cover: f.cover,
                  meta: f.meta,
                ),
                onTap: () => _openDetail(f.id, fallbackTitle: f.title),
              ),
              Positioned(
                right: 4,
                top: 4,
                child: Tooltip(
                  message: '取消收藏',
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.62),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        setState(() => widget.store.removeFavorite(f.id));
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(5),
                        child: Icon(Icons.close_rounded, size: 16),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHistory() {
    final entries = widget.store.watchHistory;
    if (entries.isEmpty) {
      return const EmptyView(text: '还没有观看记录\n播放任意影片后会自动记录到这里');
    }
    return Scrollbar(
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFF20242D)),
        itemBuilder: (context, index) => _HistoryTile(
          entry: entries[index],
          onOpen: (autoResume) => _openDetail(
            entries[index].videoId,
            fallbackTitle: entries[index].record.title,
            autoResume: autoResume,
          ),
          onRemove: () {
            setState(() => widget.store.removeHistory(entries[index].videoId));
          },
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFFFB020);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? accent : const Color(0xFF1A1E26),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.entry,
    required this.onOpen,
    required this.onRemove,
  });

  final WatchHistoryEntry entry;
  final void Function(bool autoResume) onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFFFB020);
    final rec = entry.record;
    final progress = rec.durationMs > 0
        ? (rec.positionMs / rec.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final progressText = rec.durationMs > 0
        ? '看到 ${formatPlaybackTime(rec.positionMs)} / ${formatPlaybackTime(rec.durationMs)}'
        : '看到 ${formatPlaybackTime(rec.positionMs)}';
    return InkWell(
      onTap: () => onOpen(false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 80,
                height: 120,
                child: PosterImage(url: rec.cover),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    rec.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${rec.sourceName} · 第 ${rec.episodeIndex + 1} 集 · $progressText',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      backgroundColor: const Color(0xFF1C2029),
                      valueColor: const AlwaysStoppedAnimation<Color>(accent),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '上次观看：${_timeAgo(rec.updatedAt)}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.white.withValues(alpha: 0.38),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            FilledButton.icon(
              onPressed: () => onOpen(true),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('继续观看'),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: '删除这条记录',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

String _timeAgo(int ms) {
  if (ms <= 0) return '未知时间';
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inSeconds < 60) return '刚刚';
  if (d.inMinutes < 60) return '${d.inMinutes} 分钟前';
  if (d.inHours < 24) return '${d.inHours} 小时前';
  if (d.inDays < 30) return '${d.inDays} 天前';
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}';
}