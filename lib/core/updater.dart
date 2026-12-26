import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app_info.dart';
import 'app_log.dart';
import 'app_paths.dart';
import 'network_route.dart';
import 'window_memory.dart';

/// 应用内升级（I7/I9）：检查 GitHub 最新 Release → 下载对应平台产物 →
/// Windows 下载单文件免安装 exe 并交给新版启动器解压重启，Android 调起系统安装器。
///
/// 网络策略：站点业务流量必须国内直连（见 `SiteClient`）；GitHub 访问单独处理——
/// Windows 上若系统代理（如 Clash）已开启则优先走系统代理，失败再回退直连：
/// 这样「看片时关代理、更新时开着代理」两种场景都能用，且互不影响。
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.tag,
    required this.notes,
    required this.assetName,
    required this.downloadUrl,
    required this.sizeBytes,
    required this.releasePageUrl,
  });

  /// 去掉前缀 v 的版本号，如 `1.2.0`。
  final String version;
  final String tag;

  /// Release 说明（Markdown）。
  final String notes;
  final String assetName;
  final String downloadUrl;
  final int sizeBytes;
  final String releasePageUrl;
}

class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Windows 单文件免安装版资产命名：`TVKing-win-x64-v1.4.0.exe`。
const String windowsPortableAssetPrefix = 'TVKing-win-x64-v';
const String windowsPortableAssetSuffix = '.exe';

/// 单文件启动器启动内层应用时传入的环境变量：用户实际双击的入口 exe 完整路径。
const String kLauncherExeEnv = 'TVKING_LAUNCHER_EXE';

/// Windows 单文件启动器的最小合理体积（低于 1 MB 视为无效，避免误把错误页当 exe）。
const int kMinWindowsPortableBytes = 1024 * 1024;

final RegExp _defaultPortableLauncherName = RegExp(
  r'^TVKing-win-x64-v\d+(?:\.\d+)*\.exe$',
  caseSensitive: false,
);

/// 是否是默认版本命名的单文件 exe（`TVKing-win-x64-v1.5.1.exe`）。
bool isDefaultPortableLauncherName(String name) =>
    _defaultPortableLauncherName.hasMatch(name);

/// 更新后入口 exe 的文件名：默认版本命名改为新资产名；用户自定义的文件名保持不变。
String portableLauncherTargetName(String entryName, String newAssetName) {
  if (isDefaultPortableLauncherName(entryName) &&
      newAssetName.toLowerCase().endsWith('.exe')) {
    return newAssetName;
  }
  return entryName;
}

/// 把下载好的新单文件 exe 同步替换到用户原来的入口位置（桌面 / 自定义路径）。
/// 成功返回新入口 exe 的完整路径；失败或入口不存在返回 null（调用方回退到更新目录启动）。
Future<String?> syncPortableLauncherFile({
  required File downloaded,
  required String entryPath,
  required UpdateInfo info,
}) async {
  if (!Platform.isWindows) return null;
  final sep = Platform.pathSeparator;
  final entry = File(entryPath);
  if (!await entry.exists()) return null;
  final entryDir = entry.parent.path;
  final entryName = entryPath.split(RegExp(r'[\\/]')).last;
  final targetName = portableLauncherTargetName(entryName, info.assetName);
  final target = File('$entryDir$sep$targetName');
  final samePath = target.path.toLowerCase() == entry.path.toLowerCase();
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final temp = File('$entryDir$sep.tvking-$stamp.tmp');
  File? movedEntry;
  File? movedTarget;
  try {
    await downloaded.copy(temp.path);
    if (!await looksLikeWindowsPortableExe(temp)) {
      throw const FileSystemException('同步到入口的新启动器校验未通过');
    }
    if (await entry.exists()) {
      final backup = File('$entryDir$sep.tvking-old-$stamp.bak');
      await entry.rename(backup.path);
      movedEntry = backup;
    }
    if (!samePath && await target.exists()) {
      final backup = File('$entryDir$sep.tvking-old2-$stamp.bak');
      await target.rename(backup.path);
      movedTarget = backup;
    }
    await temp.rename(target.path);
    for (final backup in [movedEntry, movedTarget]) {
      if (backup == null) continue;
      try {
        if (await backup.exists()) await backup.delete();
      } catch (_) {
        // 备份清理失败不影响新入口使用。
      }
    }
    AppLog.i('update', '入口启动文件已同步：${entry.path} → ${target.path}');
    return target.path;
  } catch (e) {
    try {
      if (await temp.exists()) await temp.delete();
    } catch (_) {}
    try {
      if (movedTarget != null &&
          await movedTarget.exists() &&
          !await target.exists()) {
        await movedTarget.rename(target.path);
      }
    } catch (_) {}
    try {
      if (movedEntry != null &&
          await movedEntry.exists() &&
          !await entry.exists()) {
        await movedEntry.rename(entry.path);
      }
    } catch (_) {}
    AppLog.w('update', '同步入口启动文件失败（将退回更新目录启动，不影响升级）：$e');
    return null;
  }
}

/// 语义化版本比较（只比较数字段；`v1.2.0` 与 `1.2.0` 等价，缺位按 0 处理）。
/// 返回 <0 表示 a 更旧，0 相等，>0 表示 a 更新。
int compareVersions(String a, String b) {
  List<int> parse(String v) {
    final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final main = clean.split(RegExp(r'[-+]')).first;
    return main
        .split('.')
        .map((e) => int.tryParse(e.trim()) ?? 0)
        .toList(growable: false);
  }

  final pa = parse(a);
  final pb = parse(b);
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// 从 GitHub `/releases/latest` 的 JSON 中解析出当前平台可用的更新信息。
/// [platform]：`windows` 或 `android`；找不到对应资产返回 null。
UpdateInfo? parseLatestRelease(
  Map<String, dynamic> json, {
  required String platform,
}) {
  final tag = (json['tag_name'] ?? '').toString().trim();
  final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
  if (version.isEmpty) return null;

  final prefix = switch (platform) {
    'windows' => windowsPortableAssetPrefix,
    'android' => 'kekys-android-v',
    _ => '',
  };
  final suffix = switch (platform) {
    'windows' => windowsPortableAssetSuffix,
    'android' => '.apk',
    _ => '',
  };
  if (prefix.isEmpty) return null;

  final assets = json['assets'];
  Map<String, dynamic>? picked;
  if (assets is List) {
    for (final raw in assets) {
      if (raw is! Map) continue;
      final name = (raw['name'] ?? '').toString();
      final url = (raw['browser_download_url'] ?? '').toString();
      if (!name.startsWith(prefix) || !name.endsWith(suffix)) continue;
      if (url.isEmpty) continue;
      final map = raw.cast<String, dynamic>();
      // 优先挑文件名与 tag 版本完全对应的资产，避免历史资产混入。
      if (name.contains(version)) {
        picked = map;
        break;
      }
      picked ??= map;
    }
  }
  if (picked == null) return null;

  return UpdateInfo(
    version: version,
    tag: tag,
    notes: (json['body'] ?? '').toString(),
    assetName: (picked['name'] ?? '').toString(),
    downloadUrl: (picked['browser_download_url'] ?? '').toString(),
    sizeBytes: (picked['size'] as num?)?.toInt() ?? 0,
    releasePageUrl:
        (json['html_url'] ?? '$kAppRepoUrl/releases').toString(),
  );
}

/// 把字节数格式化为 `12.3 MB`。
String formatBytes(int bytes) {
  if (bytes <= 0) return '大小未知';
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return unit == 0
      ? '${value.toStringAsFixed(0)} ${units[unit]}'
      : '${value.toStringAsFixed(1)} ${units[unit]}';
}

/// 判断下载到的文件是否像 Windows 单文件启动器：体积足够且开头是 PE 的 `MZ`。
Future<bool> looksLikeWindowsPortableExe(File file) async {
  try {
    if (!await file.exists()) return false;
    if (await file.length() < kMinWindowsPortableBytes) return false;
    final raf = await file.open();
    try {
      final head = await raf.read(2);
      return head.length == 2 && head[0] == 0x4D && head[1] == 0x5A;
    } finally {
      await raf.close();
    }
  } catch (_) {
    return false;
  }
}

/// 应用内升级时传给新版单文件启动器的参数：等待当前 TV King 进程退出后再解压新版。
List<String> windowsUpdateArgs(int pid) => ['--update', '--wait-pid', '$pid'];

/// 绕过全局 `HttpOverrides`（站点流量强制 DIRECT 的那个）的独立 HTTP 客户端。
/// 仅在更新检查 / 下载更新包时使用，不影响业务请求。
class _UpdaterHttpOverrides extends HttpOverrides {
  _UpdaterHttpOverrides(this.proxy);

  /// 形如 `127.0.0.1:12450`；为 null 表示直连。
  final String? proxy;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final c = super.createHttpClient(context);
    c.connectionTimeout = const Duration(seconds: 8);
    c.idleTimeout = const Duration(seconds: 15);
    if (proxy != null) {
      c.findProxy = (uri) => 'PROXY $proxy';
    }
    return c;
  }
}

class _GithubNet {
  _GithubNet(this.proxy);

  final String? proxy;

  List<bool> get attempts => [if (proxy != null) true, false];

  HttpClient client(bool useProxy) {
    late HttpClient c;
    HttpOverrides.runWithHttpOverrides(() {
      c = HttpClient();
    }, _UpdaterHttpOverrides(useProxy ? proxy : null));
    return c;
  }
}

class Updater {
  Updater._();

  static const String _apiLatest =
      'https://api.github.com/repos/IBUSHIVIP/TV-King/releases/latest';
  static const String _userAgent = 'kekys-updater/$kAppVersion';

  static const MethodChannel _channel = MethodChannel('kekys/updater');

  /// 当前平台标识：windows / android / other。
  static String get currentPlatform {
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    return 'other';
  }

  /// 更新包下载目录：
  /// - Windows：`%APPDATA%\kekys\updates`（下次启动时自动清理旧包）
  /// - Android：应用缓存目录 `updates/`（与 FileProvider 的 cache-path 对应）
  static Future<Directory> updatesDir() async {
    if (Platform.isAndroid || Platform.isIOS) {
      final tmp = await getTemporaryDirectory();
      return Directory('${tmp.path}${Platform.pathSeparator}updates');
    }
    return Directory('${AppPaths.dataDir}${Platform.pathSeparator}updates');
  }

  /// 启动时清理上一次更新残留（单文件 exe / 旧 APK）。
  static Future<void> cleanupStale() async {
    try {
      final dir = await updatesDir();
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {
          // 文件可能仍被更新脚本占用，忽略，下次再清。
        }
      }
    } catch (_) {}
  }

  /// 自动识别可用代理：Windows 系统代理或正在运行的本机代理客户端。
  static Future<String?> detectSystemProxy() async {
    final detection = await ProxyAutoDetector.detect(force: true);
    return detection.address;
  }

  /// 检查最新版本：有新版本返回 [UpdateInfo]，已是最新返回 null；网络/解析失败抛 [UpdateException]。
  static Future<UpdateInfo?> checkForUpdate({String? platform}) async {
    final plat = platform ?? currentPlatform;
    if (plat != 'windows' && plat != 'android') {
      throw const UpdateException('当前平台不支持应用内更新，请到发布页查看。');
    }
    final proxy = await detectSystemProxy();
    final net = _GithubNet(proxy);
    for (final useProxy in net.attempts) {
      final client = net.client(useProxy);
      try {
        final req = await client
            .getUrl(Uri.parse(_apiLatest))
            .timeout(const Duration(seconds: 9));
        req.headers.set('User-Agent', _userAgent);
        req.headers.set('Accept', 'application/vnd.github+json');
        req.headers.set('X-GitHub-Api-Version', '2022-11-28');
        final resp = await req.close().timeout(const Duration(seconds: 12));
        final body = await resp
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode == 404) {
          throw const UpdateException('仓库尚未发布任何版本。');
        }
        if (resp.statusCode == 403) {
          throw const UpdateException(
            'GitHub 接口访问受限（可能是请求次数超限），请稍后再试，或到发布页手动下载。',
          );
        }
        if (resp.statusCode != 200) {
          throw HttpException('GitHub API HTTP ${resp.statusCode}');
        }
        final decoded = jsonDecode(body);
        if (decoded is! Map) {
          throw const FormatException('release json is not a map');
        }
        final info = parseLatestRelease(
          decoded.cast<String, dynamic>(),
          platform: plat,
        );
        if (info == null) {
          throw UpdateException(
            '最新版本 ${decoded['tag_name'] ?? ''} 中找不到当前平台的安装包，请到发布页查看：$kAppRepoUrl/releases',
          );
        }
        AppLog.i(
          'update',
          '检查更新成功：当前 v$kAppVersion，最新 ${info.tag}'
              '（proxy=$useProxy，asset=${info.assetName}，${formatBytes(info.sizeBytes)}）',
        );
        if (compareVersions(info.version, kAppVersion) <= 0) return null;
        return info;
      } on UpdateException {
        rethrow;
      } catch (e) {
        AppLog.w('update', '检查更新失败（proxy=$useProxy）：$e');
      } finally {
        client.close(force: true);
      }
    }
    throw UpdateException(
      '无法连接 GitHub 检查更新。国内网络可能访问受限，请临时开启系统代理或本机代理客户端后重试，'
      '或前往发布页手动下载：$kAppRepoUrl/releases',
    );
  }

  /// 下载更新包到 [savePath]（先写 `.part` 再改名，失败自动清理）。返回下载好的文件。
  static Future<File> downloadUpdate(
    UpdateInfo info, {
    required String savePath,
    void Function(int received, int total)? onProgress,
  }) async {
    final proxy = await detectSystemProxy();
    final net = _GithubNet(proxy);
    final part = File('$savePath.part');
    Object? lastErr;
    for (final useProxy in net.attempts) {
      final client = net.client(useProxy);
      IOSink? sink;
      try {
        final req = await client
            .getUrl(Uri.parse(info.downloadUrl))
            .timeout(const Duration(seconds: 15));
        req.headers.set('User-Agent', _userAgent);
        req.headers.set('Accept', 'application/octet-stream');
        final resp = await req.close().timeout(const Duration(seconds: 25));
        if (resp.statusCode != 200) {
          await resp.drain<void>();
          throw HttpException('HTTP ${resp.statusCode}');
        }
        await part.parent.create(recursive: true);
        if (await part.exists()) await part.delete();
        sink = part.openWrite();
        var received = 0;
        final total = resp.contentLength > 0
            ? resp.contentLength
            : info.sizeBytes;
        var lastReport = 0;
        await for (final chunk in resp.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          received += chunk.length;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (onProgress != null &&
              (now - lastReport >= 120 || received == total)) {
            lastReport = now;
            onProgress(received, total);
          }
        }
        await sink.flush();
        await sink.close();
        sink = null;
        if (received == 0) {
          throw const HttpException('下载内容为空');
        }
        if (total > 0 && received < total) {
          throw HttpException('下载不完整（$received/$total）');
        }
        final file = File(savePath);
        if (await file.exists()) await file.delete();
        await part.rename(savePath);
        onProgress?.call(received, total);
        AppLog.i(
          'update',
          '更新包下载完成：$savePath（${formatBytes(received)}，proxy=$useProxy）',
        );
        return file;
      } catch (e) {
        try {
          await sink?.close();
        } catch (_) {}
        lastErr = e;
        AppLog.w('update', '下载更新包失败（proxy=$useProxy）：$e');
        try {
          if (await part.exists()) await part.delete();
        } catch (_) {}
      } finally {
        client.close(force: true);
      }
    }
    throw UpdateException(
      '下载更新包失败（${lastErr ?? '网络错误'}）。可临时开启代理后重试，或前往发布页手动下载：$kAppRepoUrl/releases',
    );
  }

  /// Windows：启动刚下载的新版单文件 exe（附带 `--wait-pid <当前PID>`），然后退出当前进程。
  ///
  /// 新版单文件启动器会等待旧进程退出 → 将内嵌程序解压到
  /// `%LOCALAPPDATA%\TVKing\versions\<新版本>\` → 启动新 `kekys.exe` → 清理旧版本目录。
  /// 用户数据在 `%APPDATA%\kekys`，不受影响。正常情况下不会返回；出错时抛 [UpdateException]。
  static Future<void> applyWindowsUpdate(UpdateInfo info, File launcher) async {
    if (!Platform.isWindows) {
      throw const UpdateException('只有 Windows 版本使用这套更新流程。');
    }
    final sep = Platform.pathSeparator;

    // 1) 简单校验下载文件，避免把错误页 / 半截文件当新版启动器运行。
    if (!await looksLikeWindowsPortableExe(launcher)) {
      throw const UpdateException(
        '更新包不是有效的 Windows 单文件程序（可能下载不完整），已终止更新。请重试或到发布页手动下载。',
      );
    }

    // 2) 确认能写入启动器所在目录（下载目录在 %APPDATA% 下，正常都可写）。
    final probe = File('${launcher.parent.path}$sep.kekys_update_probe');
    try {
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
    } catch (_) {
      throw UpdateException('更新目录不可写：${launcher.parent.path}');
    }

    // 3) 把新单文件 exe 同步替换到用户原来的入口位置（桌面 / 自定义路径），
    //    这样桌面 exe 不会停留在旧版，也避免下次双击旧 exe 把运行版本拉回去。
    var launchPath = launcher.path;
    final entryPath = Platform.environment[kLauncherExeEnv]?.trim();
    if (entryPath != null && entryPath.isNotEmpty) {
      final entry = File(entryPath);
      if (entry.path.toLowerCase() != launcher.path.toLowerCase() &&
          await entry.exists()) {
        final synced = await syncPortableLauncherFile(
          downloaded: launcher,
          entryPath: entryPath,
          info: info,
        );
        if (synced != null) {
          launchPath = synced;
        }
      }
    }

    // 4) 保存窗口状态与日志，启动新版单文件启动器，等待旧进程退出后由它完成解压与重启。
    try {
      await WindowMemory.saveNow();
    } catch (_) {}
    AppLog.i(
      'update',
      '准备安装 v${info.version}：启动新版单文件程序 $launchPath'
      '（等待当前进程 $pid 退出后解压到 LocalAppData）',
    );
    await Process.start(
      launchPath,
      windowsUpdateArgs(pid),
      mode: ProcessStartMode.detached,
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
    exit(0);
  }

  /// Android：调起系统安装程序安装已下载的 APK。
  /// 未授予「安装未知应用」权限时先跳到系统授权页并抛 [UpdateException] 提示用户返回重试。
  static Future<void> installAndroidUpdate(File apk) async {
    if (!Platform.isAndroid) {
      throw const UpdateException('只有 Android 版本使用系统安装器。');
    }
    try {
      final canInstall = await _channel.invokeMethod<bool>('canInstall') ?? true;
      if (!canInstall) {
        await _channel.invokeMethod<void>('openInstallSettings');
        throw const UpdateException(
          '请先在系统设置中允许「TV King」安装未知应用，返回后再点一次「下载并安装」。',
        );
      }
      await _channel.invokeMethod<void>('installApk', {'path': apk.path});
      AppLog.i('update', '已调起系统安装器：${apk.path}');
    } on UpdateException {
      rethrow;
    } on PlatformException catch (e) {
      throw UpdateException('调起系统安装失败：${e.message ?? e.code}');
    } on MissingPluginException {
      throw const UpdateException('当前版本不支持应用内安装，请从发布页手动下载 APK。');
    }
  }
}