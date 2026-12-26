import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/app_log.dart';
import '../core/local_store.dart';
import '../core/models.dart';
import '../core/network_check.dart';
import '../core/site_client.dart';
import '../core/updater.dart';
import '../data/site_repository.dart';
import 'detail_page.dart';
import 'library_page.dart';
import 'network_diagnostics_dialog.dart';
import 'settings_dialog.dart';
import 'show_page.dart';
import 'theme.dart';
import 'widgets/common.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store});

  final LocalStore store;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final SiteRepository _repo = SiteRepository(
    client: SiteClient(routeMode: () => widget.store.siteRouteMode),
  );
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

  /// I7：启动后静默检查到的新版本（设置图标上显示小圆点，不打扰观看）。
  UpdateInfo? _availableUpdate;
  bool _autoUpdateChecked = false;
  bool _settingsOpen = false;

  @override
  void initState() {
    super.initState();
    _loadChannel(1);
    _checkEgress();
    // 启动 3 秒后静默检查更新；失败只写日志，不打扰用户。
    Future<void>.delayed(const Duration(seconds: 3), _autoCheckUpdate);
  }

  Future<void> _autoCheckUpdate() async {
    if (_autoUpdateChecked || !mounted) return;
    _autoUpdateChecked = true;
    try {
      final info = await Updater.checkForUpdate();
      if (!mounted || info == null) return;
      setState(() => _availableUpdate = info);
      if (_settingsOpen) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('发现新版本 v${info.version}，可在「设置与关于」中直接升级'),
            duration: const Duration(seconds: 8),
            persist: false,
            action: SnackBarAction(
              label: '查看更新',
              onPressed: () => _openSettings(initialUpdate: info),
            ),
          ),
        );
    } catch (e) {
      AppLog.w('update', '启动时自动检查更新失败: $e');
    }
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

  Future<void> _openFolder(String dir) async {
    if (!Platform.isWindows) return;
    try {
      await Process.run('explorer.exe', [dir]);
    } catch (e) {
      AppLog.w('app', '打开目录失败 $dir: $e');
    }
  }

  /// I7：「设置与关于」——外观主题切换、应用内升级、关于信息；I10 增加网络与代理。
  void _openSettings({UpdateInfo? initialUpdate}) {
    FocusScope.of(context).unfocus();
    _settingsOpen = true;
    final routeModeBefore = widget.store.siteRouteMode;
    showKekysSettingsDialog(
      context,
      store: widget.store,
      egress: _egress,
      onOpenFolder: _openFolder,
      initialUpdate: initialUpdate ?? _availableUpdate,
      onUpdateFound: (info) {
        if (mounted) setState(() => _availableUpdate = info);
      },
    ).whenComplete(() {
      _settingsOpen = false;
      if (!mounted) return;
      // 改了线路模式：立即按新模式重试当前页面并重新自检出口 IP。
      if (widget.store.siteRouteMode != routeModeBefore) {
        setState(() => _checkingIp = true);
        _checkEgress();
        if (_showSearch) {
          _runSearch(_keyword);
        } else {
          _channelCache.remove(_channelId);
          _loadChannel(_channelId);
        }
      }
    });
  }

  /// 顶栏右上角「设置与关于」按钮：有可用更新时显示琥珀小圆点（并写入语义标签）。
  Widget _settingsButton({required double iconSize}) {
    final c = context.c;
    final hasUpdate = _availableUpdate != null;
    return IconButton(
      tooltip: hasUpdate ? '设置与关于（有新版本 v${_availableUpdate!.version}）' : '设置与关于',
      onPressed: () => _openSettings(),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(Icons.settings_outlined, size: iconSize),
          if (hasUpdate)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: c.accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bg, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = KekysSpace.page(context);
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
            Divider(height: 1, color: context.c.divider, indent: horizontal),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryBar() {
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    final history = widget.store.searchHistory;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        KekysSpace.page(context),
        0,
        compact ? 8 : 12,
        8,
      ),
      child: Row(
        children: [
          Icon(Icons.history_rounded, size: 16, color: c.textTertiary),
          const SizedBox(width: 6),
          Text('最近搜索', style: t.bodySmall?.copyWith(color: c.textSecondary)),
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
            child: const Text('清空'),
          ),
        ],
      ),
    );
  }

  Widget _searchField({required bool compact}) {
    final c = context.c;
    final t = context.t;
    return TextField(
      controller: _searchController,
      textInputAction: TextInputAction.search,
      onSubmitted: _runSearch,
      style: t.bodyMedium?.copyWith(
        color: c.textPrimary,
        fontSize: compact ? 15 : 13.5,
      ),
      decoration: InputDecoration(
        hintText: '搜索影片、演员…',
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        prefixIconConstraints: BoxConstraints(
          minWidth: compact ? 44 : 38,
          minHeight: compact ? 44 : 36,
        ),
        contentPadding: EdgeInsets.symmetric(vertical: 0, horizontal: 12),
      ),
    );
  }

  Widget _buildTopBar() {
    final compact = isCompactWidth(context);
    return compact ? _buildCompactTopBar() : _buildWideTopBar();
  }

  /// 品牌标识：附件 SVG 渲染出的图标（圆角矩形）+ 「TV King」名称。
  Widget _brandLogo({required bool compact}) {
    final size = compact ? 32.0 : 36.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(compact ? 9 : 10),
          child: Image.asset(
            'assets/branding/tv_king_icon.png',
            width: size,
            height: size,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          ),
        ),
        SizedBox(width: compact ? 6 : 8),
        Text(
          'TV King',
          style: context.t.titleLarge?.copyWith(
            fontSize: compact ? 20 : null,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }

  Widget _buildCompactTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Column(
        children: [
          Row(
            children: [
              _brandLogo(compact: true),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(height: 44, child: _searchField(compact: true)),
              ),
              _settingsButton(iconSize: 22),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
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
              IconButton(
                tooltip: '筛选',
                onPressed: _openFilter,
                icon: const Icon(Icons.tune_rounded, size: 22),
              ),
              IconButton(
                tooltip: '收藏',
                onPressed: () => _openLibrary(0),
                icon: const Icon(Icons.favorite_border_rounded, size: 22),
              ),
              IconButton(
                tooltip: '历史',
                onPressed: () => _openLibrary(1),
                icon: const Icon(Icons.history_rounded, size: 22),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWideTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 10),
      child: Row(
        children: [
          _brandLogo(compact: false),
          const SizedBox(width: 22),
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
          SizedBox(width: 280, height: 38, child: _searchField(compact: false)),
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
          const SizedBox(width: 2),
          _settingsButton(iconSize: 20),
        ],
      ),
    );
  }

  Widget _buildSearchSummary() {
    final c = context.c;
    final t = context.t;
    return Padding(
      padding: EdgeInsets.fromLTRB(KekysSpace.page(context), 0, 12, 8),
      child: Row(
        children: [
          Flexible(
            child: Text(
              '搜索「$_keyword」',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.titleSmall,
            ),
          ),
          const SizedBox(width: 10),
          if (!_loading && _error == null)
            Text(
              '共 ${_cards.length} 部',
              style: t.bodySmall?.copyWith(color: c.textTertiary),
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
        extra: OutlinedButton.icon(
          onPressed: () => showNetworkDiagnosticsDialog(context),
          icon: const Icon(Icons.travel_explore_rounded, size: 18),
          label: const Text('网络诊断'),
        ),
      );
    }
    if (_cards.isEmpty) {
      return EmptyView(text: _showSearch ? '没有找到相关影片' : '当前频道暂无内容');
    }
    return LayoutBuilder(
      builder: (context, constraints) => Scrollbar(
        controller: _scrollController,
        child: GridView.builder(
          controller: _scrollController,
          padding: KekysSpace.grid(context),
          gridDelegate: gridDelegateFor(constraints.maxWidth),
          itemCount: _cards.length,
          itemBuilder: (context, index) {
            final card = _cards[index];
            return VideoCardTile(card: card, onTap: () => _openDetail(card));
          },
        ),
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
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    final foreign = info.status == EgressStatus.foreign;
    final bg = foreign ? c.dangerSurface : c.surfaceRaised;
    final border = foreign ? c.dangerBorder : c.border;
    final fg = foreign ? c.dangerText : c.textSecondary;
    final icon = foreign ? Icons.wifi_off_rounded : Icons.info_outline_rounded;
    final retry = TextButton.icon(
      onPressed: checking ? null : onRetry,
      style: TextButton.styleFrom(
        foregroundColor: fg,
        disabledForegroundColor: fg.withValues(alpha: 0.6),
      ),
      icon: checking
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh_rounded, size: 16),
      label: const Text('重新检测'),
    );
    final text = Text(
      info.message,
      style: t.bodyMedium?.copyWith(fontSize: compact ? 13.5 : 13, color: fg),
    );
    final margin = KekysSpace.page(context);
    return Container(
      margin: EdgeInsets.fromLTRB(margin, 0, margin, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(KekysSpace.radiusCard),
        border: Border.all(color: border),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(icon, size: 18, color: fg),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: text),
                  ],
                ),
                Align(alignment: Alignment.centerRight, child: retry),
              ],
            )
          : Row(
              children: [
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 10),
                Expanded(child: text),
                const SizedBox(width: 8),
                retry,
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
          constraints: BoxConstraints(minHeight: compact ? 44 : 34),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 14 : 14,
            vertical: compact ? 10 : 8,
          ),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
          ),
          child: Text(
            label,
            style: t.labelMedium?.copyWith(
              fontSize: compact ? 15 : 15,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.onAccent : c.textSecondary,
            ),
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
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    return InkWell(
      borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: compact ? 38 : 30),
        padding: EdgeInsets.only(left: 12, right: 2),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: t.bodySmall?.copyWith(
                fontSize: compact ? 13 : 12.5,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(width: 2),
            Semantics(
              button: true,
              label: '删除搜索历史 $label',
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onDelete,
                child: Padding(
                  padding: EdgeInsets.all(compact ? 8 : 6),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: c.textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}