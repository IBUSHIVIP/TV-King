import 'package:material_ui/material_ui.dart';

import '../core/local_store.dart';
import '../core/models.dart';
import '../data/site_repository.dart';
import 'detail_page.dart';
import 'widgets/common.dart';

/// 影视库：筛选（类型 / 地区 / 语言 / 年份 / 排序）+ 分页。
class FilterPage extends StatefulWidget {
  const FilterPage({
    super.key,
    required this.repo,
    required this.store,
    required this.channelId,
    required this.channelName,
  });

  final SiteRepository repo;
  final LocalStore store;
  final int channelId;
  final String channelName;

  @override
  State<FilterPage> createState() => _FilterPageState();
}

class _FilterPageState extends State<FilterPage> {
  final ScrollController _scroll = ScrollController();

  ShowPage? _data;
  String _url = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(SiteRepository.showUrl(widget.channelId));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load(String url) async {
    setState(() {
      _url = url;
      _error = null;
      _loading = true;
    });
    try {
      final data = await widget.repo.fetchShow(url);
      if (!mounted || _url != url) return;
      setState(() {
        _data = data;
        _loading = false;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (!mounted || _url != url) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _openDetail(VideoCard card) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetailPage(
          repo: widget.repo,
          store: widget.store,
          videoId: card.id,
          fallbackTitle: card.title,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            const Divider(height: 1),
            if (_data != null) _buildFilters(_data!.filters),
            if (_loading && _data != null)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    const accent = Color(0xFFFFB020);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 24, 8),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.tune_rounded, color: accent, size: 20),
          const SizedBox(width: 8),
          Text(
            '影视库 · ${widget.channelName}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          Text(
            '点选条件筛选，底部翻页',
            style: TextStyle(
              fontSize: 12.5,
              color: Colors.white.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters(List<FilterGroup> groups) {
    return Container(
      color: const Color(0xFF0E1014),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 10),
      child: Column(
        children: [
          for (final group in groups)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      '${group.label}:',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.white.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final opt in group.options)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _FilterChip(
                                label: opt.name,
                                active: opt.active,
                                onTap: () {
                                  if (!opt.active && !_loading) _load(opt.url);
                                },
                              ),
                            ),
                          if (group.options.any((o) => o.active))
                            const SizedBox(width: 58),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return ErrorView(
        message: _error!,
        onRetry: () => _load(_url),
        extra: _data != null
            ? OutlinedButton.icon(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('返回'),
              )
            : null,
      );
    }
    if (_data == null) {
      return const LoadingView(text: '正在加载影视库…');
    }
    final data = _data!;
    if (data.items.isEmpty) {
      return const EmptyView(text: '该筛选条件下暂无影片');
    }
    return Column(
      children: [
        Expanded(
          child: Scrollbar(
            controller: _scroll,
            child: GridView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 176,
                childAspectRatio: 0.56,
                crossAxisSpacing: 16,
                mainAxisSpacing: 18,
              ),
              itemCount: data.items.length,
              itemBuilder: (context, index) {
                final card = data.items[index];
                return VideoCardTile(
                  card: card,
                  onTap: () => _openDetail(card),
                );
              },
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          color: const Color(0xFF0E1014),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: (!_loading && data.prevUrl != null)
                    ? () => _load(data.prevUrl!)
                    : null,
                icon: const Icon(Icons.chevron_left_rounded, size: 20),
                label: const Text('上一页'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Text(
                  '第 ${data.page} 页',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white70,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: (!_loading && data.nextUrl != null)
                    ? () => _load(data.nextUrl!)
                    : null,
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
                iconAlignment: IconAlignment.end,
                label: const Text('下一页'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFFFB020);
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? accent : const Color(0xFF1A1E26),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            height: 1.2,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }
}