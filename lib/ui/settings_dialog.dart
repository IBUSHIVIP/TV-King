import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/app_info.dart';
import '../core/app_log.dart';
import '../core/app_paths.dart';
import '../core/local_store.dart';
import '../core/network_check.dart';
import '../core/network_route.dart';
import '../core/updater.dart';
import 'network_diagnostics_dialog.dart';
import 'theme.dart';

/// 打开「设置与关于」对话框：外观主题切换（跟随系统 / 浅色 / 深色）+ 应用内升级 + 关于信息。
Future<void> showKekysSettingsDialog(
  BuildContext context, {
  required LocalStore store,
  EgressInfo? egress,
  Future<void> Function(String dir)? onOpenFolder,
  UpdateInfo? initialUpdate,
  ValueChanged<UpdateInfo>? onUpdateFound,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SettingsDialog(
      store: store,
      egress: egress,
      onOpenFolder: onOpenFolder,
      initialUpdate: initialUpdate,
      onUpdateFound: onUpdateFound,
    ),
  );
}

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog({
    required this.store,
    required this.egress,
    required this.onOpenFolder,
    required this.initialUpdate,
    required this.onUpdateFound,
  });

  final LocalStore store;
  final EgressInfo? egress;
  final Future<void> Function(String dir)? onOpenFolder;
  final UpdateInfo? initialUpdate;
  final ValueChanged<UpdateInfo>? onUpdateFound;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  UpdateInfo? _info;
  bool _checking = false;
  bool _downloading = false;
  String? _error;
  String _status = '';
  int _received = 0;
  int _total = 0;
  ProxyDetection? _proxy;
  bool _proxyLoaded = false;

  @override
  void initState() {
    super.initState();
    _info = widget.initialUpdate;
    if (_info == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate());
    } else {
      _status = '发现新版本，可直接在应用内升级。';
    }
    _refreshProxy();
  }

  Future<void> _refreshProxy() async {
    final proxy = await ProxyAutoDetector.detect(force: true);
    if (!mounted) return;
    setState(() {
      _proxy = proxy;
      _proxyLoaded = true;
    });
  }

  void _selectRouteMode(SiteRouteMode mode) {
    if (widget.store.siteRouteMode == mode) return;
    // 线路模式变化后清空上一次的出口选择，下一次站点请求会按新模式重新判定。
    SiteNetwork.setActiveProxy(null);
    widget.store.setSiteRouteMode(mode);
    setState(() {});
    _refreshProxy();
  }

  Future<void> _checkUpdate() async {
    if (_checking || _downloading) return;
    setState(() {
      _checking = true;
      _error = null;
      _status = '正在检查更新…';
    });
    try {
      final info = await Updater.checkForUpdate();
      if (!mounted) return;
      setState(() {
        _checking = false;
        _info = info;
        _status = info == null ? '已是最新版本（${appVersionLabel()}）' : '发现新版本，可直接在应用内升级。';
      });
      if (info != null) widget.onUpdateFound?.call(info);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _error = e is UpdateException ? e.message : '$e';
        _status = '';
      });
    }
  }

  Future<void> _startUpdate() async {
    final info = _info;
    if (info == null || _downloading) return;
    setState(() {
      _downloading = true;
      _error = null;
      _received = 0;
      _total = info.sizeBytes;
      _status = '正在下载更新包…';
    });
    try {
      final dir = await Updater.updatesDir();
      final sep = Platform.pathSeparator;
      final safeName = info.assetName
          .split(RegExp(r'[\\/]'))
          .last
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final name = safeName.isNotEmpty ? safeName : 'TVKing-update.bin';
      final file = await Updater.downloadUpdate(
        info,
        savePath: '${dir.path}$sep$name',
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            _total = total > 0 ? total : info.sizeBytes;
          });
        },
      );
      if (!mounted) return;
      if (Platform.isWindows) {
        setState(() => _status = '下载完成，正在静默安装到当前安装目录并重启…');
        await widget.store.flush();
        // 正常不会返回：会启动安装包原地静默升级、自动重启新版并退出当前进程。
        await Updater.applyWindowsUpdate(info, file);
      } else {
        setState(() => _status = '下载完成，正在调起系统安装程序…');
        await Updater.installAndroidUpdate(file);
        if (!mounted) return;
        setState(() {
          _downloading = false;
          _status = '已调起系统安装程序，请按提示完成安装；安装完成后重新打开 TV King 即可。';
        });
      }
    } catch (e) {
      if (!mounted) return;
      AppLog.e('update', '应用内更新失败: $e');
      setState(() {
        _downloading = false;
        _error = e is UpdateException ? e.message : '$e';
        _status = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    final isWindows = Platform.isWindows;
    final egress = widget.egress;
    final egressText = egress == null
        ? '检测中…'
        : (egress.ip.isEmpty
              ? '未知（${egress.message}）'
              : '${egress.ip}（${egress.location}）');
    final platformText = isWindows ? 'Flutter Windows 桌面端（安装版）' : 'Flutter Android 端';
    final labelStyle = t.labelSmall?.copyWith(color: c.textTertiary);
    final valueStyle = t.bodySmall?.copyWith(
      color: c.textPrimary,
      height: 1.5,
    );
    final maxHeight = MediaQuery.sizeOf(context).height * (compact ? 0.68 : 0.72);
    final horizontal = compact ? 16.0 : 24.0;

    return PopScope(
      canPop: !_downloading,
      child: AlertDialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 40,
          vertical: 24,
        ),
        titlePadding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 6),
        contentPadding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 8),
        actionsPadding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 12),
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/branding/tv_king_icon.png',
                width: 30,
                height: 30,
                filterQuality: FilterQuality.medium,
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(child: Text('设置与关于')),
          ],
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 520, maxHeight: maxHeight),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ---------------- 外观主题 ----------------
                _SectionLabel('外观主题', style: labelStyle),
                const SizedBox(height: 6),
                Text(
                  '跟随系统，或固定为深色 / 浅色，立即生效并记住选择。',
                  style: t.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ChoiceChip(
                      label: '跟随系统',
                      semanticsLabel: '主题：跟随系统',
                      icon: Icons.brightness_auto_rounded,
                      selected: widget.store.themeMode == LocalStore.themeSystem,
                      onTap: () {
                        setState(
                          () => widget.store.setThemeMode(LocalStore.themeSystem),
                        );
                      },
                    ),
                    _ChoiceChip(
                      label: '浅色',
                      semanticsLabel: '主题：浅色',
                      icon: Icons.light_mode_rounded,
                      selected: widget.store.themeMode == LocalStore.themeLight,
                      onTap: () {
                        setState(
                          () => widget.store.setThemeMode(LocalStore.themeLight),
                        );
                      },
                    ),
                    _ChoiceChip(
                      label: '深色',
                      semanticsLabel: '主题：深色',
                      icon: Icons.dark_mode_rounded,
                      selected: widget.store.themeMode == LocalStore.themeDark,
                      onTap: () {
                        setState(
                          () => widget.store.setThemeMode(LocalStore.themeDark),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Divider(height: 1, color: c.divider),
                const SizedBox(height: 14),

                // ---------------- 网络与代理（I10） ----------------
                _SectionLabel('网络与代理', style: labelStyle),
                const SizedBox(height: 6),
                Text(
                  '站点仅对国内 IP 开放。智能模式优先直连原站点；直连失败时，自动识别 Windows 系统代理或正在运行的本机代理客户端（如 SakuraCat、Clash），改走该代理，海报与播放器同步跟随；关闭代理后自动恢复原站直连。',
                  style: t.bodySmall?.copyWith(
                    color: c.textSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in SiteRouteMode.values)
                      _ChoiceChip(
                        label: mode.label,
                        semanticsLabel: '线路模式：${mode.label}，${mode.description}',
                        icon: switch (mode) {
                          SiteRouteMode.auto => Icons.auto_awesome_rounded,
                          SiteRouteMode.direct => Icons.lan_outlined,
                          SiteRouteMode.systemProxy => Icons.swap_horiz_rounded,
                        },
                        selected: widget.store.siteRouteMode == mode,
                        onTap: () => _selectRouteMode(mode),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _proxy == null || !_proxy!.hasProxy
                              ? Icons.wifi_tethering_off_rounded
                              : Icons.wifi_tethering_rounded,
                          size: 16,
                          color: c.textTertiary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          !_proxyLoaded
                              ? '正在自动识别代理…'
                              : (_proxy == null || !_proxy!.hasProxy
                                    ? '未检测到系统代理或本机代理客户端'
                                    : _proxy!.isLocalApp
                                    ? '本机代理：${_proxy!.clientName ?? '代理客户端'}（${_proxy!.address}，系统代理未开启）'
                                    : '系统代理：${_proxy!.address}'),
                          style: t.bodySmall?.copyWith(
                            color: c.textSecondary,
                            fontSize: compact ? 13 : 12.5,
                          ),
                        ),
                      ],
                    ),
                    TextButton.icon(
                      onPressed: () {
                        showNetworkDiagnosticsDialog(context).whenComplete(() {
                          if (mounted) _refreshProxy();
                        });
                      },
                      icon: const Icon(Icons.travel_explore_rounded, size: 16),
                      label: const Text('网络诊断'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(height: 1, color: c.divider),
                const SizedBox(height: 14),

                // ---------------- 软件更新 ----------------
                _SectionLabel('软件更新', style: labelStyle),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '当前版本 ${appVersionLabel()}',
                        style: t.bodyMedium?.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (_checking)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                if (_status.isNotEmpty)
                  Text(
                    _status,
                    style: t.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                if (_info != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    decoration: BoxDecoration(
                      color: c.surfaceRaised,
                      borderRadius: BorderRadius.circular(KekysSpace.radiusCard),
                      border: Border.all(color: c.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.system_update_alt_rounded,
                              size: 18,
                              color: c.accentInk,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '发现新版本 v${_info!.version}',
                                style: t.titleSmall?.copyWith(
                                  fontSize: compact ? 15 : 14.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_info!.assetName} · ${formatBytes(_info!.sizeBytes)}',
                          style: t.bodySmall?.copyWith(
                            color: c.textSecondary,
                            fontSize: compact ? 12.5 : 12,
                          ),
                        ),
                        if (_notesPreview(_info!.notes).isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            _notesPreview(_info!.notes),
                            style: t.bodySmall?.copyWith(
                              color: c.textSecondary,
                              height: 1.5,
                              fontSize: compact ? 13 : 12.5,
                            ),
                          ),
                        ],
                        if (_downloading) ...[
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: _total > 0
                                  ? (_received / _total).clamp(0.0, 1.0)
                                  : null,
                              minHeight: 6,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _total > 0
                                ? '已下载 ${formatBytes(_received)} / ${formatBytes(_total)}（${(_received * 100 / _total).clamp(0, 100).toStringAsFixed(0)}%）'
                                : '已下载 ${formatBytes(_received)}',
                            style: t.bodySmall?.copyWith(color: c.textSecondary),
                          ),
                        ],
                        if (isWindows) ...[
                          const SizedBox(height: 6),
                          Text(
                            '将自动安装到当前安装目录（${AppPaths.installDir}），'
                            '覆盖原路径并自动重启；收藏、历史、设置与开机自启选择均保留。',
                            style: t.bodySmall?.copyWith(
                              color: c.textSecondary,
                              height: 1.5,
                              fontSize: compact ? 12.5 : 12,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _downloading ? null : _startUpdate,
                            icon: _downloading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.rocket_launch_rounded,
                                    size: 18,
                                  ),
                            label: Text(
                              _downloading
                                  ? '升级中，请稍候…'
                                  : (isWindows ? '下载并安装更新' : '下载并安装'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: c.dangerSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.dangerBorder),
                    ),
                    child: Text(
                      _error!,
                      style: t.bodySmall?.copyWith(
                        color: c.dangerText,
                        height: 1.5,
                        fontSize: compact ? 13 : 12.5,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: (_checking || _downloading) ? null : _checkUpdate,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(_checking ? '正在检查…' : '检查更新'),
                ),
                const SizedBox(height: 18),
                Divider(height: 1, color: c.divider),
                const SizedBox(height: 14),

                // ---------------- 关于 ----------------
                _SectionLabel('关于', style: labelStyle),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: Image.asset(
                        'assets/branding/tv_king_icon.png',
                        width: 46,
                        height: 46,
                        filterQuality: FilterQuality.medium,
                        excludeFromSemantics: true,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$kAppName  ${appVersionLabel()}',
                            style: t.titleSmall?.copyWith(
                              fontSize: compact ? 15.5 : 15,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '$platformText · 智能直连 / 代理兼容 · 仅供个人学习与自用',
                            style: t.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('出口 IP（直连）', style: labelStyle),
                SelectableText(egressText, style: valueStyle),
                const SizedBox(height: 8),
                Text('数据目录（收藏 / 历史 / 设置）', style: labelStyle),
                SelectableText(AppPaths.dataDir, style: valueStyle),
                const SizedBox(height: 8),
                Text('日志文件（1 MB 轮转，保留最近 3 份）', style: labelStyle),
                SelectableText(
                  AppLog.filePath.isEmpty
                      ? '${AppLog.defaultLogDir()}${Platform.pathSeparator}app.log'
                      : AppLog.filePath,
                  style: valueStyle,
                ),
                const SizedBox(height: 8),
                Text('项目仓库 / 发布页', style: labelStyle),
                SelectableText(kAppRepoUrl, style: valueStyle),
                if (isWindows && widget.onOpenFolder != null) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          final dir = AppLog.dirPath.isEmpty
                              ? AppLog.defaultLogDir()
                              : AppLog.dirPath;
                          widget.onOpenFolder!(dir);
                        },
                        icon: const Icon(Icons.description_outlined, size: 16),
                        label: const Text('打开日志目录'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => widget.onOpenFolder!(AppPaths.dataDir),
                        icon: const Icon(Icons.folder_open_rounded, size: 16),
                        label: const Text('打开数据目录'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: _downloading ? null : () => Navigator.of(context).pop(),
            child: Text(_downloading ? '升级中…' : '关闭'),
          ),
        ],
      ),
    );
  }

  static String _notesPreview(String raw) {
    final lines = raw
        .split('\n')
        .map(
          (l) => l
              .replaceAll('**', '')
              .replaceAll('`', '')
              .replaceFirst(RegExp(r'^[\s#>*\-]+'), '')
              .trim(),
        )
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return '';
    final text = lines.take(7).join('\n');
    return text.length > 380 ? '${text.substring(0, 380)}…' : text;
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: style);
  }
}

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    required this.label,
    required this.semanticsLabel,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String semanticsLabel;
  final IconData icon;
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
      label: semanticsLabel,
      child: InkWell(
        borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 44 : 36),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 11,
            vertical: compact ? 9 : 7,
          ),
          decoration: BoxDecoration(
            color: selected ? c.accent : c.surfaceRaised,
            borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
            border: Border.all(color: selected ? c.accent : c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.check_rounded : icon,
                size: 17,
                color: selected ? c.onAccent : c.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: t.labelMedium?.copyWith(
                  fontSize: compact ? 14.5 : 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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