import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 应用数据目录解析：
/// - Windows：`%APPDATA%\kekys`（与 I1–I5 保持一致，旧数据可直接沿用）
/// - Android / iOS：`getApplicationSupportDirectory()`（应用私有目录，无需存储权限）
class AppPaths {
  AppPaths._();

  static String? _dataDir;

  static bool get isMobile => Platform.isAndroid || Platform.isIOS;

  static Future<String> init() async {
    if (_dataDir != null) return _dataDir!;
    try {
      if (isMobile) {
        final dir = await getApplicationSupportDirectory();
        _dataDir = dir.path;
      } else {
        final base =
            Platform.environment['APPDATA'] ??
            Platform.environment['HOME'] ??
            Directory.current.path;
        _dataDir = '$base${Platform.pathSeparator}kekys';
      }
    } catch (_) {
      final base =
          Platform.environment['HOME'] ?? Directory.systemTemp.path;
      _dataDir = '$base${Platform.pathSeparator}kekys';
    }
    return _dataDir!;
  }

  static String _fallback() {
    if (Platform.isAndroid || Platform.isIOS) {
      // path_provider 尚未就绪时的兜底（正常情况下 main 里已经 init 过）。
      return '${Directory.systemTemp.path}${Platform.pathSeparator}kekys';
    }
    final base =
        Platform.environment['APPDATA'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    return '$base${Platform.pathSeparator}kekys';
  }

  /// 数据根目录（收藏 / 历史 / 窗口位置 / 日志都在它下面）。
  static String get dataDir => _dataDir ?? _fallback();

  static String get logDir => '$dataDir${Platform.pathSeparator}logs';

  static String get stateFile => '$dataDir${Platform.pathSeparator}state.json';
}