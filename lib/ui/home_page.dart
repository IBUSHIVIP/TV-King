import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/app_info.dart';
import '../core/app_log.dart';
import '../core/local_store.dart';
import '../core/models.dart';
import '../core/network_check.dart';
import '../data/site_repository.dart';
import 'detail_page.dart';
import 'library_page.dart';
import 'show_page.dart';
import 'widgets/common.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store});

  final LocalStore store;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final SiteRepository _repo = SiteRepository();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final Map<int, List<VideoCard>> _channelCache = {};

  int _channelId = 1;
  bool _showSearch = false;
  String _keyword = '';
  List<VideoCard> _cards = const [];
  bool _loading = true;
  String? _error;

  /// I5：启动时的出口 IP 自检结果（境内正常 / 境外提示 / 检测失败）。
  EgressInfo? _egress;
  bool _checkingIp = true;

  @override
  void initState() {
    super.initState();
    _loadChannel(1);
    _checkEgress();
  }

  Future<void> _checkEgress() async {
    final info = await NetworkCheck.checkEgressIp();
    AppLog.i(
      'netcheck',
      '出口 IP 自检: ${info.status.name} ip=${info.ip.isEmpty ? '-' : info.ip} '
          'loc=${info.location.isEmpty ? '-' : info.location}',
    );
    if (!mounted) return;
    setState(() {
      _egress = info;
      _checkingIp = false;
    });
  }

  void _retryEgress() {
    if (_checkingIp) return;
    setState(() => _checkingIp = true);
    _checkEgress();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadChannel(int id) async {
    setState(() {
      _channelId = id;
      _showSearch = false;
      _keyword = '';
      _searchController.clear();
      _error = null;
      _loading = true;
      _cards = const [];
    });
    final cached = _channelCache[id];
    if (cached != null) {
      setState(() {
        _cards = cached;
        _loading = false;
      });
      _jumpToTop();
      return;
    }
    try {
      final cards = await _repo.fetchChannel(id);
      _channelCache[id] = cards;
      if (!mounted || _channelId != id || _showSearch) return;
      setState(() {
        _cards = cards;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || _channelId != id || _showSearch) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _runSearch(String raw) async {
    final kw = raw.trim();
    if (kw.isEmpty) return;
    FocusScope.of(context).unfocus();
    widget.store.addSearchHistory(kw);
    setState(() {
      _showSearch = true;
      _keyword = kw;
      _error = null;
      _loading = true;
      _cards = const [];
    });
    try {
      final cards = await _repo.search(kw);
      if (!mounted || !_showSearch || _keyword != kw) return;
      setState(() {
        _cards = cards;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || !_showSearch || _keyword != kw) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
    _jumpToTop();
  }

  void _jumpToTop() {
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _openDetail(VideoCard card) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetailPage(
          repo: _repo,
          store: widget.store,
          videoId: card.id,
          fallbackTitle: card.title,
        ),
      ),
    );
  }

  void _openFilter() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FilterPage(
          repo: _repo,
          store: widget.store,
          channelId: _channelId,
          channelName: SiteRepository.channels[_channelId] ?? '',
        ),
      ),
    );
  }

  void _openLibrary(int tab) {
    FocusScope.of(context).unfocus();
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => LibraryPage(
              repo: _repo,
              store: widget.store,
              initialTab: tab,
            ),
          ),
        )
        .then((_) {
          if (mounted) setState(() {});
        });
  }

  String get _dataDir {
    final base =
        Platform.environment['APPDATA'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    return '$base${Platform.pathSeparator}kekys';
  }

  Future<void> _openFolder(String dir) async {
    if (!Platform.isWindows) return;
    try {
      await Process.run('explorer.exe', [dir]);
    } catch (e) {
      AppLog.w('app', '打开目录失败 $dir: $e');
    }
  }

  void _openAbout() {
    FocusScope.of(context).unfocus();
    final egress = _egress;
    final egressText = egress == null
        ? '检测中…'
        : (egress.ip.isEmpty
            ? '未知（${egress.message}）'
            : '${egress.ip}（${egress.location}）');
    final labelStyle = TextStyle(
      fontSize: 12.5,
      color: Colors.white.withValues(alpha: 0.45),
    );
    final valueStyle = TextStyle(
      fontSize: 12.5,
      height: 1.5,
      color: Colors.white.withValues(alpha: 0.85),
    );
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161A21),
        title: const Row(
          children: [
            Icon(Icons.live_tv_rounded, color: Color(0xFFFFB020), size: 24),
            SizedBox(width: 8),
            Text('关于 可可影视', style: TextStyle(fontSize: 17)),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$kAppName PC 客户端  ${appVersionLabel()}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text('Flutter Windows 桌面端 · 国内 IP 直连 · 仅供个人学习与自用', style: labelStyle),
                const SizedBox(height: 16),
                Text('出口 IP', style: labelStyle),
                SelectableText(egressText, style: valueStyle),
                const SizedBox(height: 8),
                Text('数据目录（收藏 / 历史 / 窗口位置）', style: labelStyle),
                SelectableText(_dataDir, style: valueStyle),
                const SizedBox(height: 8),
                Text('日志文件（1 MB 轮转，保留最近 3 份）', style: labelStyle),
                SelectableText(
                  AppLog.filePath.isEmpty ? AppLog.defaultLogDir() : AppLog.filePath,
                  style: valueStyle,
                ),
                const SizedBox(height: 8),
                Text('项目仓库', style: labelStyle),
                SelectableText(kAppRepoUrl, style: valueStyle),
              ],
            ),
          ),
        ),
        actions: [
          if (Platform.isWindows)
            TextButton(
              onPressed: () {
                final dir = AppLog.dirPath.isEmpty ? AppLog.defaultLogDir() : AppLog.dirPath;
                _openFolder(dir);
              },
              child: const Text('打开日志目录'),
            ),
          if (Platform.isWindows)
            TextButton(
              onPressed: () => _openFolder(_dataDir),
              child: const Text('打开数据目录'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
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
            if (_egress != null && _egress!.shouldWarn)
              _EgressBanner(
                info: _egress!,
                checking: _checkingIp,
                onRetry: _retryEgress,
              ),
            if (_showSearch) _buildSearchSummary(),
            if (!_showSearch && widget.store.searchHistory.isNotEmpty)
              _buildHistoryBar(),
            const Divider(height: 1),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryBar() {
    final history = widget.store.searchHistory;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 12, 8),
      child: Row(
        children: [
          Icon(
            Icons.history_rounded,
            size: 16,
            color: Colors.white.withValues(alpha: 0.4),
          ),
          const SizedBox(width: 6),
          Text(
            '最近搜索',
            style: TextStyle(
              fontSize: 12.5,
              color: Colors.white.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final kw in history)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _HistoryChip(
                        label: kw,
                        onTap: () {
                          _searchController.text = kw;
                          _runSearch(kw);
                        },
                        onDelete: () {
                          setState(() => widget.store.removeSearchHistory(kw));
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              setState(() => widget.store.clearSearchHistory());
            },
            child: const Text('清空', style: TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    const accent = Color(0xFFFFB020);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 12),
      child: Row(
        children: [
          const Icon(Icons.live_tv_rounded, color: accent, size: 26),
          const SizedBox(width: 8),
          const Text(
            '可可影视',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 26),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in SiteRepository.channels.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _ChannelTab(
                        label: entry.value,
                        selected: !_showSearch && _channelId == entry.key,
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          _loadChannel(entry.key);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 300,
            height: 40,
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onSubmitted: _runSearch,
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                hintText: '搜索影片、演员…',
                hintStyle: TextStyle(
                  fontSize: 13.5,
                  color: Colors.white.withValues(alpha: 0.35),
                ),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                filled: true,
                fillColor: const Color(0xFF1A1E26),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton.icon(
            onPressed: _openFilter,
            icon: const Icon(Icons.tune_rounded, size: 18),
            label: const Text('筛选'),
          ),
          const SizedBox(width: 2),
          TextButton.icon(
            onPressed: () => _openLibrary(0),
            icon: const Icon(Icons.favorite_border_rounded, size: 18),
            label: const Text('收藏'),
          ),
          TextButton.icon(
            onPressed: () => _openLibrary(1),
            icon: const Icon(Icons.history_rounded, size: 18),
            label: const Text('历史'),
          ),
          IconButton(
            tooltip: '关于',
            onPressed: _openAbout,
            icon: const Icon(Icons.info_outline_rounded, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchSummary() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 16, 8),
      child: Row(
        children: [
          Text(
            '搜索「$_keyword」',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 10),
          if (!_loading && _error == null)
            Text(
              '共 ${_cards.length} 部',
              style: TextStyle(
                fontSize: 12.5,
                color: Colors.white.withValues(alpha: 0.45),
              ),
            ),
          const Spacer(),
          TextButton(
            onPressed: () {
              FocusScope.of(context).unfocus();
              _loadChannel(_channelId);
            },
            child: const Text('返回频道'),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const SkeletonGrid();
    }
    if (_error != null) {
      return ErrorView(
        message: _error!,
        onRetry: () {
          if (_showSearch) {
            _runSearch(_keyword);
          } else {
            _channelCache.remove(_channelId);
            _loadChannel(_channelId);
          }
        },
      );
    }
    if (_cards.isEmpty) {
      return EmptyView(text: _showSearch ? '没有找到相关影片' : '当前频道暂无内容');
    }
    return Scrollbar(
      controller: _scrollController,
      child: GridView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 176,
          childAspectRatio: 0.56,
          crossAxisSpacing: 16,
          mainAxisSpacing: 18,
        ),
        itemCount: _cards.length,
        itemBuilder: (context, index) {
          final card = _cards[index];
          return VideoCardTile(card: card, onTap: () => _openDetail(card));
        },
      ),
    );
  }
}

class _EgressBanner extends StatelessWidget {
  const _EgressBanner({
    required this.info,
    required this.checking,
    required this.onRetry,
  });

  final EgressInfo info;
  final bool checking;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final foreign = info.status == EgressStatus.foreign;
    final bg = foreign ? const Color(0xFF3A1D1D) : const Color(0xFF1E232D);
    final border = foreign ? const Color(0xFF7A3636) : const Color(0xFF2C3340);
    final fg = foreign ? const Color(0xFFFF9E9E) : Colors.white70;
    final icon = foreign ? Icons.wifi_off_rounded : Icons.info_outline_rounded;
    return Container(
      margin: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              info.message,
              style: TextStyle(fontSize: 13, height: 1.45, color: fg),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: checking ? null : onRetry,
            icon: checking
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('重新检测'),
          ),
        ],
      ),
    );
  }
}

class _ChannelTab extends StatelessWidget {
  const _ChannelTab({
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }
}

class _HistoryChip extends StatelessWidget {
  const _HistoryChip({
    required this.label,
    required this.onTap,
    required this.onDelete,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(left: 11, right: 6, top: 4, bottom: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1E26),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onDelete,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(
                  Icons.close_rounded,
                  size: 13,
                  color: Colors.white.withValues(alpha: 0.45),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
