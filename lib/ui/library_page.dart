import 'package:material_ui/material_ui.dart';

import '../core/local_store.dart';
import '../core/models.dart';
import '../data/site_repository.dart';
import 'detail_page.dart';
import 'theme.dart';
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
    final c = context.c;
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
            style: FilledButton.styleFrom(
              backgroundColor: c.dangerText,
              foregroundColor: c.isDark
                  ? const Color(0xFF3A0B0B)
                  : Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空历史'),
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
            Divider(height: 1, color: context.c.divider),
            Expanded(child: _tab == 0 ? _buildFavorites() : _buildHistory()),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTabPills(int favCount, int hisCount) {
    return [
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
    ];
  }

  Widget _buildTopBar(int favCount, int hisCount) {
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    if (compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 8, 8),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: '返回',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 2),
                Icon(Icons.video_library_rounded, color: c.accentInk, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '我的片库',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleMedium?.copyWith(fontSize: 19),
                  ),
                ),
                if (_tab == 1 && hisCount > 0)
                  TextButton.icon(
                    onPressed: _confirmClearHistory,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    label: const Text('清空历史'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Row(children: _buildTabPills(favCount, hisCount)),
            ),
          ],
        ),
      );
    }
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
          Icon(Icons.video_library_rounded, color: c.accentInk, size: 20),
          const SizedBox(width: 8),
          Text('我的片库', style: t.titleLarge?.copyWith(fontSize: 18)),
          const SizedBox(width: 22),
          ..._buildTabPills(favCount, hisCount),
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
      return const EmptyView(
        text: '还没有收藏的影片\n在影片详情页点右上角「收藏」即可加入',
      );
    }
    final compact = isCompactWidth(context);
    return LayoutBuilder(
      builder: (context, constraints) => Scrollbar(
        child: GridView.builder(
          padding: KekysSpace.grid(context),
          gridDelegate: gridDelegateFor(constraints.maxWidth),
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
                  right: 2,
                  top: 2,
                  child: Semantics(
                    button: true,
                    label: '取消收藏 ${f.title}',
                    child: Tooltip(
                      message: '取消收藏',
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.72),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: InkWell(
                          customBorder: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          onTap: () {
                            setState(() => widget.store.removeFavorite(f.id));
                          },
                          child: Padding(
                            padding: EdgeInsets.all(compact ? 9 : 7),
                            child: Icon(
                              Icons.close_rounded,
                              size: compact ? 18 : 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHistory() {
    final entries = widget.store.watchHistory;
    if (entries.isEmpty) {
      return const EmptyView(text: '还没有观看记录\n播放任意影片后会自动记录到这里');
    }
    final compact = isCompactWidth(context);
    final horizontal = KekysSpace.page(context);
    return Scrollbar(
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          horizontal,
          compact ? 10 : 14,
          horizontal,
          compact ? 20 : 28,
        ),
        itemCount: entries.length,
        separatorBuilder: (_, _) =>
            Divider(height: 1, color: context.c.divider),
        itemBuilder: (context, index) => _HistoryTile(
          entry: entries[index],
          compact: compact,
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
          constraints: BoxConstraints(minHeight: compact ? 40 : 34),
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 14 : 14,
            vertical: compact ? 8 : 7,
          ),
          decoration: BoxDecoration(
            color: selected ? c.accent : c.surfaceRaised,
            borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
            border: Border.all(color: selected ? c.accent : c.border),
          ),
          child: Text(
            label,
            style: t.labelMedium?.copyWith(
              fontSize: compact ? 14.5 : 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.onAccent : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.entry,
    required this.compact,
    required this.onOpen,
    required this.onRemove,
  });

  final WatchHistoryEntry entry;
  final bool compact;
  final void Function(bool autoResume) onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final rec = entry.record;
    final progress = rec.durationMs > 0
        ? (rec.positionMs / rec.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final progressText = rec.durationMs > 0
        ? '看到 ${formatPlaybackTime(rec.positionMs)} / ${formatPlaybackTime(rec.durationMs)}'
        : '看到 ${formatPlaybackTime(rec.positionMs)}';
    final poster = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: compact ? 68 : 80,
        height: compact ? 102 : 120,
        child: PosterImage(url: rec.cover),
      ),
    );
    final titleStyle = t.titleSmall?.copyWith(fontSize: compact ? 15.5 : 16);
    final metaText =
        '${rec.sourceName} · 第 ${rec.episodeIndex + 1} 集 · $progressText';
    final progressBar = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: progress,
        minHeight: 4,
        backgroundColor: c.progressTrack,
      ),
    );
    final timeText = '上次观看：${_timeAgo(rec.updatedAt)}';

    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onOpen(false),
              child: poster,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: () => onOpen(false),
                    child: Text(
                      rec.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    metaText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  progressBar,
                  const SizedBox(height: 6),
                  Text(timeText, style: t.bodySmall),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: () => onOpen(true),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('继续观看'),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '删除这条记录',
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: onRemove,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return InkWell(
      onTap: () => onOpen(false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            poster,
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    rec.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    metaText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  progressBar,
                  const SizedBox(height: 8),
                  Text(timeText, style: t.bodySmall),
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