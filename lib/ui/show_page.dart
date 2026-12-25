import 'package:material_ui/material_ui.dart';

import '../core/local_store.dart';
import '../core/models.dart';
import '../data/site_repository.dart';
import 'detail_page.dart';
import 'theme.dart';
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
    final compact = isCompactWidth(context);
    final hasData = _data != null;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            Divider(height: 1, color: context.c.divider),
            if (hasData) _buildFilters(_data!.filters),
            if (hasData && !compact) _buildPagerBar(_data!),
            if (_loading && hasData)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(8, compact ? 6 : 8, 16, compact ? 6 : 8),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 2),
          Icon(Icons.tune_rounded, color: c.accentInk, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '影视库 · ${widget.channelName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.titleMedium?.copyWith(
                fontSize: compact ? 19 : 18,
              ),
            ),
          ),
          if (!compact)
            Text(
              '点选条件即时筛选',
              style: t.bodySmall?.copyWith(color: c.textTertiary),
            ),
        ],
      ),
    );
  }

  Widget _buildFilters(List<FilterGroup> groups) {
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    final horizontal = KekysSpace.page(context);
    return Container(
      padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 10),
      child: Column(
        children: [
          for (final group in groups)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: compact ? 44 : 52,
                    child: Text(
                      group.label,
                      style: t.bodySmall?.copyWith(
                        fontSize: compact ? 13 : 13,
                        color: c.textTertiary,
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

  Widget _buildPager(ShowPage data, {bool compact = false}) {
    return Row(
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
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '第 ${data.page} 页',
            style: context.t.labelMedium?.copyWith(
              color: context.c.textSecondary,
              fontWeight: FontWeight.w600,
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
    );
  }

  /// 桌面端分页条放在网格上方（Apple HIG：不要把关键控件放在窗口最底部，窗口底边可能被遮挡）。
  Widget _buildPagerBar(ShowPage data) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 6),
      child: Align(
        alignment: Alignment.centerRight,
        child: _buildPager(data),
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
    final compact = isCompactWidth(context);
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Scrollbar(
              controller: _scroll,
              child: GridView.builder(
                controller: _scroll,
                padding: KekysSpace.grid(context),
                gridDelegate: gridDelegateFor(constraints.maxWidth),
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
        ),
        // 手机端分页条放在底部，拇指更容易够到。
        if (compact)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: _buildPager(data, compact: true),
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
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 40 : 30),
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(
            horizontal: 11,
            vertical: compact ? 8 : 5,
          ),
          decoration: BoxDecoration(
            color: active ? c.accent : c.surfaceRaised,
            borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
            border: Border.all(color: active ? c.accent : c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (active) ...[
                Icon(Icons.check_rounded, size: 14, color: c.onAccent),
                const SizedBox(width: 3),
              ],
              Text(
                label,
                style: t.labelMedium?.copyWith(
                  fontSize: compact ? 14 : 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? c.onAccent : c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}