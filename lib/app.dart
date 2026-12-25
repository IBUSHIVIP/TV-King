import 'dart:io' show Platform;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_info.dart';
import 'core/app_log.dart';
import 'core/local_store.dart';
import 'core/window_memory.dart';
import 'core/window_theme.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

class KekysApp extends StatefulWidget {
  const KekysApp({super.key, required this.store});

  final LocalStore store;

  @override
  State<KekysApp> createState() => _KekysAppState();
}

class _KekysAppState extends State<KekysApp> with WidgetsBindingObserver {
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 主题外观变化（设置里切换）时立即重建整站主题。
    widget.store.addListener(_onStoreChanged);
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        // 关闭窗口前把窗口位置 / 尺寸立刻落盘（仅 Windows 生效）。
        await WindowMemory.saveNow();
        AppLog.i('app', '正常退出');
        return AppExitResponse.exit;
      },
    );
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeMetrics() {
    // 窗口大小变化（含最大化/还原）时防抖保存。
    WindowMemory.scheduleSave();
  }

  @override
  void didChangePlatformBrightness() {
    // 系统深浅色变化时原生标题栏可能被系统重置，强制重新下发一次应用主题。
    WindowTheme.invalidate();
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    _lifecycle?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  ThemeMode _themeModeOf(String name) {
    return switch (name) {
      LocalStore.themeLight => ThemeMode.light,
      LocalStore.themeDark => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  @override
  Widget build(BuildContext context) {
    final modeName = widget.store.themeMode;
    final mode = _themeModeOf(modeName);
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: KekysTheme.light(),
      darkTheme: KekysTheme.dark(),
      themeMode: mode,
      home: HomePage(store: widget.store),
      builder: (context, child) {
        // 按外观设置（跟随系统 / 固定浅色 / 固定深色）与窗口宽度实时选择色板与字号刻度。
        final mq = MediaQuery.of(context);
        final dark = switch (mode) {
          ThemeMode.dark => true,
          ThemeMode.light => false,
          ThemeMode.system => mq.platformBrightness == Brightness.dark,
        };
        final palette = dark ? KekysPalette.dark : KekysPalette.light;
        final compact = mq.size.width < 700;
        final theme = KekysTheme.build(palette: palette, compact: compact);
        _syncShellTheme(palette);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemUiStyleFor(palette),
          child: Theme(
            data: theme,
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }

  /// 把主题同步到窗口外框：Windows 原生标题栏（显示「TV King」那一行）颜色 / 深浅模式，
  /// 以及 Android 状态栏、导航栏图标与底色。
  void _syncShellTheme(KekysPalette palette) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      WindowTheme.apply(
        dark: palette.isDark,
        background: palette.bg,
        text: palette.textPrimary,
        border: palette.border,
      );
      if (!Platform.isWindows) {
        SystemChrome.setSystemUIOverlayStyle(systemUiStyleFor(palette));
      }
    });
  }
}