import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';

import 'core/app_log.dart';
import 'core/local_store.dart';
import 'core/window_memory.dart';
import 'ui/home_page.dart';

class KekysApp extends StatefulWidget {
  const KekysApp({super.key, required this.store});

  final LocalStore store;

  static const Color bg = Color(0xFF0E1014);
  static const Color surface = Color(0xFF161A21);
  static const Color surfaceHigh = Color(0xFF1C2029);
  static const Color accent = Color(0xFFFFB020);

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
        // 关闭窗口前把窗口位置 / 尺寸立刻落盘（I5）。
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
    final scheme = ColorScheme.fromSeed(
      seedColor: KekysApp.accent,
      brightness: Brightness.dark,
    ).copyWith(primary: KekysApp.accent, surface: KekysApp.surface);

    return MaterialApp(
      title: '可可影视',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: scheme,
        scaffoldBackgroundColor: KekysApp.bg,
        canvasColor: KekysApp.bg,
        cardColor: KekysApp.surface,
        dividerColor: const Color(0xFF20242D),
        appBarTheme: const AppBarTheme(
          backgroundColor: KekysApp.bg,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: KekysApp.accent,
            foregroundColor: Colors.black,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(fontSize: 14, height: 1.5),
        ),
      ),
      home: HomePage(store: widget.store),
    );
  }
}