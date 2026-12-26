import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 应用目录解析（I13 安装版）：
/// - Windows：程序安装目录 = `kekys.exe` 所在目录；收藏 / 历史 / 设置 / 窗口位置 /
///   日志 / 更新包全部写入「安装目录\TVKingData」，不再写到 `%APPDATA%` 或 `%LOCALAPPDATA%`。
///   注意不能叫 `data`：Flutter Windows 运行时的 `data\` 目录存放 app.so / flutter_assets，
///   用户数据用独立文件夹避免与运行时资源混在一起。
/// - 首次从旧便携版升级到安装版时，自动把 `%APPDATA%\kekys` 下的 `state.json`、
///   `window.json` 复制到新数据目录（只复制、不删除旧文件，旧文件由用户自行决定是否清理）。
/// - Android / iOS：`getApplicationSupportDirectory()`（应用私有目录，无需存储权限）。
class AppPaths {
  AppPaths._();

  /// Windows 安装目录下统一存放运行数据的子文件夹名。
  static const String dataFolderName = 'TVKingData';

  static String? _dataDir;
  static String? _installDir;
  static final List<String> _migratedFiles = <String>[];

  static bool get isMobile => Platform.isAndroid || Platform.isIOS;

  /// 当前 Windows 安装目录；未初始化时按当前 exe 位置兜底。
  static String get installDir => _installDir ?? _defaultWindowsInstallDir;

  /// Windows 安装目录下的数据根目录（`<安装目录>\TVKingData`）。
  static String get windowsDataDir =>
      '$installDir${Platform.pathSeparator}$dataFolderName';

  /// 纯函数：给定安装目录，返回其下的数据目录（供升级/测试复用）。
  static String windowsDataDirFor(String dir) {
    final clean = _trimTrailingSeparators(dir);
    return '$clean${Platform.pathSeparator}$dataFolderName';
  }

  /// 纯函数：给定安装目录，返回安装目录内 exe 的路径。
  static String windowsExePathFor(String dir) {
    final clean = _trimTrailingSeparators(dir);
    return '$clean${Platform.pathSeparator}kekys.exe';
  }

  /// 本次启动从旧数据目录迁移过来的文件名（供启动日志记录）。
  static List<String> get migratedFiles => List.unmodifiable(_migratedFiles);

  /// 初始化数据目录。
  ///
  /// [installDir] / [legacyDataDir] 仅用于测试注入：
  /// - 生产启动不传参数：Windows 安装目录取当前 exe 所在目录，并尝试从
  ///   `%APPDATA%\kekys` 迁移旧数据。
  /// - 测试传 [installDir] 时不会读取真实用户目录；同时传 [legacyDataDir] 可验证迁移。
  static Future<String> init({
    String? installDir,
    String? legacyDataDir,
  }) async {
    if (isMobile) {
      if (_dataDir != null) return _dataDir!;
      try {
        final dir = await getApplicationSupportDirectory();
        _dataDir = dir.path;
      } catch (_) {
        final base = Platform.environment['HOME'] ?? Directory.systemTemp.path;
        _dataDir = '$base${Platform.pathSeparator}kekys';
      }
      return _dataDir!;
    }

    if (installDir == null && _dataDir != null) return _dataDir!;

    final root = _trimTrailingSeparators(
      installDir ?? _defaultWindowsInstallDir,
    );
    final data = windowsDataDirFor(root);
    _installDir = root;
    _dataDir = data;
    _migratedFiles.clear();

    try {
      await Directory(data).create(recursive: true);
    } catch (_) {
      // 目录不可写不阻断启动：后续写盘失败由各模块自行兜底并记录日志。
    }

    // 只有正式启动（未注入安装目录）才读取真实旧目录；或测试显式传入旧目录。
    final legacy = installDir == null
        ? (legacyDataDir ?? _defaultLegacyWindowsDataDir)
        : legacyDataDir;
    if (legacy != null &&
        !_samePath(_trimTrailingSeparators(legacy), data)) {
      await _migrateLegacyData(legacy, data);
    }
    return data;
  }

  static Future<void> _migrateLegacyData(
    String legacyDir,
    String newDataDir,
  ) async {
    final sep = Platform.pathSeparator;
    for (final name in const ['state.json', 'window.json']) {
      try {
        final src = File('$legacyDir$sep$name');
        final dst = File('$newDataDir$sep$name');
        if (!await src.exists() || await dst.exists()) continue;
        await dst.parent.create(recursive: true);
        await src.copy(dst.path);
        _migratedFiles.add(name);
      } catch (_) {
        // 单个文件迁移失败不影响启动；旧文件仍在原处。
      }
    }
  }

  /// 仅用于测试：重置缓存状态。
  static void resetForTest() {
    _dataDir = null;
    _installDir = null;
    _migratedFiles.clear();
  }

  static String get _defaultWindowsInstallDir {
    try {
      return File(Platform.resolvedExecutable).parent.path;
    } catch (_) {
      return Directory.current.path;
    }
  }

  static String get _defaultLegacyWindowsDataDir {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return '$appData${Platform.pathSeparator}kekys';
      }
    }
    final base =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return '$base${Platform.pathSeparator}kekys';
  }

  static String _trimTrailingSeparators(String path) {
    var p = path.trim();
    if (p.isEmpty) return p;
    while (p.length > 1 && (p.endsWith('/') || p.endsWith('\\'))) {
      // 保留 Windows 盘符根目录（如 `C:\`）。
      if (p.length == 3 && p[1] == ':') break;
      p = p.substring(0, p.length - 1);
    }
    return p;
  }

  static bool _samePath(String a, String b) {
    String norm(String p) =>
        _trimTrailingSeparators(p.replaceAll('/', '\\')).toLowerCase();
    return norm(a) == norm(b);
  }

  static String _fallback() {
    if (isMobile) {
      // path_provider 尚未就绪时的兜底（正常情况下 main 里已经 init 过）。
      return '${Directory.systemTemp.path}${Platform.pathSeparator}kekys';
    }
    return windowsDataDirFor(_defaultWindowsInstallDir);
  }

  /// 数据根目录（收藏 / 历史 / 窗口位置 / 日志 / 更新包都在它下面）。
  static String get dataDir => _dataDir ?? _fallback();

  static String get logDir => '$dataDir${Platform.pathSeparator}logs';

  static String get stateFile => '$dataDir${Platform.pathSeparator}state.json';

  static String get windowFile =>
      '$dataDir${Platform.pathSeparator}window.json';

  static String get updatesDir => '$dataDir${Platform.pathSeparator}updates';
}