import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_log.dart';
import 'core/local_store.dart';
import 'core/window_memory.dart';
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
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        // 关闭窗口前把窗口位置 / 尺寸立刻落盘（仅 Windows 生效）。
        await WindowMemory.saveNow();
        AppLog.i('app', '正常退出');
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void didChangeMetrics() {
    // 窗口大小变化（含最大化/还原）时防抖保存。
    WindowMemory.scheduleSave();
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '可可影视',
      debugShowCheckedModeBanner: false,
      theme: KekysTheme.light(),
      darkTheme: KekysTheme.dark(),
      themeMode: ThemeMode.system,
      home: HomePage(store: widget.store),
      builder: (context, child) {
        // 按系统外观（深/浅）与窗口宽度实时选择色板与字号刻度：
        // 不提供应用内深浅切换，遵循系统的外观设置（Apple HIG: Color / Dark Mode）。
        final mq = MediaQuery.of(context);
        final dark = mq.platformBrightness == Brightness.dark;
        final palette = dark ? KekysPalette.dark : KekysPalette.light;
        final compact = mq.size.width < 700;
        final theme = KekysTheme.build(palette: palette, compact: compact);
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
}