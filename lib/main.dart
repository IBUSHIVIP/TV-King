import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';
import 'core/app_info.dart';
import 'core/app_log.dart';
import 'core/app_paths.dart';
import 'core/local_store.dart';
import 'core/network_route.dart';
import 'core/updater.dart';
import 'core/window_memory.dart';

/// 全局 HTTP 覆盖：海报等 `Image.network` 也跟随站点当前线路（直连 / 系统代理）
/// 并跳过证书校验，避免资源域证书问题导致图片加载失败。
class _AppHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..connectionTimeout = const Duration(seconds: 20)
      ..badCertificateCallback = ((certificate, host, port) => true)
      ..findProxy = SiteNetwork.findProxyFor;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _AppHttpOverrides();
  // 先解析平台数据目录：Windows 为安装目录\TVKingData（首次自动迁移旧 %APPDATA%\kekys 数据），
  // Android 为应用私有目录。
  await AppPaths.init();
  AppLog.init(dir: AppPaths.logDir);
  // 清理上一次应用内更新留下的安装包 / 解压目录（失败忽略）。
  await Updater.cleanupStale();
  AppLog.i(
    'app',
    '==== 启动 $kAppName ${appVersionLabel()} | '
        '${Platform.operatingSystem} ${Platform.operatingSystemVersion} ====',
  );
  if (Platform.isWindows) {
    AppLog.i('app', '安装目录：${AppPaths.installDir}；数据目录：${AppPaths.dataDir}');
    if (AppPaths.migratedFiles.isNotEmpty) {
      AppLog.i(
        'app',
        '已从旧数据目录迁移：${AppPaths.migratedFiles.join('、')} → ${AppPaths.dataDir}',
      );
    }
  }
  FlutterError.onError = (FlutterErrorDetails details) {
    AppLog.e('flutter', details.exceptionAsString(), null, details.stack);
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    AppLog.e('dart', '$error', null, stack);
    return true;
  };
  MediaKit.ensureInitialized();
  await WindowMemory.restore();
  final store = await LocalStore.init();
  runApp(KekysApp(store: store));
  WindowMemory.startAutoSave();
  // 原生窗口在 Flutter 首帧渲染后才 Show 出来，最大化要等它显示之后再应用。
  Future<void>.delayed(
    const Duration(milliseconds: 400),
    WindowMemory.applyPendingMaximize,
  );
  AppLog.i('app', '界面已启动');
}