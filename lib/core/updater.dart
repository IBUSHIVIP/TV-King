import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app_info.dart';
import 'app_log.dart';
import 'app_paths.dart';
import 'window_memory.dart';

/// 应用内升级（I7）：检查 GitHub 最新 Release → 下载对应平台产物 → 静默替换并重启（Windows）
/// 或调起系统安装器（Android）。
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
    'windows' => 'kekys-win-x64-v',
    'android' => 'kekys-android-v',
    _ => '',
  };
  final suffix = switch (platform) {
    'windows' => '.zip',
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

/// 生成 Windows 免安装版「退出后替换文件并重启」的 PowerShell 脚本（隐藏运行）。
/// 逻辑：等待旧进程退出 → 最多重试 15 次把 [srcDir] 下的文件覆盖到 [dstDir] →
/// 写日志 → 启动 [exePath]；失败也会尝试重新启动旧版本并在日志里记录原因。
String buildWindowsApplyScript({
  required int pid,
  required String srcDir,
  required String dstDir,
  required String exePath,
  required String logPath,
}) {
  String psq(String v) => "'${v.replaceAll("'", "''")}'";
  final lines = <String>[
    r"$ErrorActionPreference = 'Stop'",
    '\$pidToWait = $pid',
    r'$deadline = (Get-Date).AddSeconds(30)',
    r'while ((Get-Process -Id $pidToWait -ErrorAction SilentlyContinue) -and ((Get-Date) -lt $deadline)) { Start-Sleep -Milliseconds 250 }',
    'Start-Sleep -Milliseconds 900',
    '\$src = ${psq(srcDir)}',
    '\$dst = ${psq(dstDir)}',
    '\$exe = ${psq(exePath)}',
    '\$log = ${psq(logPath)}',
    'try {',
    r'  for ($i = 0; $i -lt 15; $i++) {',
    '    try {',
    r"      Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force -ErrorAction Stop",
    '      break',
    '    } catch {',
    r'      if ($i -eq 14) { throw }',
    '      Start-Sleep -Milliseconds 500',
    '    }',
    '  }',
    r'  "OK $(Get-Date -Format o)" | Out-File -FilePath $log -Encoding utf8',
    r'  Start-Process -FilePath $exe -WorkingDirectory $dst',
    '} catch {',
    r'  "FAIL $_" | Out-File -FilePath $log -Encoding utf8 -Append',
    r'  try { Start-Process -FilePath $exe -WorkingDirectory $dst } catch {}',
    '  exit 1',
    '}',
  ];
  return '\uFEFF${lines.join('\r\n')}\r\n';
}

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

  /// 启动时清理上一次更新残留（旧 zip / 解压目录 / 旧 APK）。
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

  /// 尝试读取 Windows 系统代理（Internet Settings）。非 Windows 或未开启返回 null。
  static Future<String?> detectSystemProxy() async {
    if (!Platform.isWindows) return null;
    try {
      final enable = await Process.run('reg', [
        'query',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        '/v',
        'ProxyEnable',
      ]);
      final enableOut = '${enable.stdout}';
      if (!RegExp(
        r'ProxyEnable\s+REG_DWORD\s+0x0*1',
        caseSensitive: false,
      ).hasMatch(enableOut)) {
        return null;
      }
      final server = await Process.run('reg', [
        'query',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        '/v',
        'ProxyServer',
      ]);
      final serverOut = '${server.stdout}';
      final m = RegExp(r'ProxyServer\s+REG_SZ\s+(.+)').firstMatch(serverOut);
      var value = m?.group(1)?.trim() ?? '';
      if (value.isEmpty) return null;
      if (value.contains('=')) {
        String? picked;
        for (final part in value.split(';')) {
          final idx = part.indexOf('=');
          if (idx <= 0) continue;
          final scheme = part.substring(0, idx).trim().toLowerCase();
          final addr = part.substring(idx + 1).trim();
          if (addr.isEmpty) continue;
          if (scheme == 'https') {
            picked = addr;
            break;
          }
          if (scheme == 'http') picked ??= addr;
        }
        value = picked ?? '';
      }
      value = value.replaceFirst(RegExp(r'^[a-zA-Z]+://'), '').trim();
      // 去掉尾部路径（部分代理配置形如 127.0.0.1:12450/）
      final slash = value.indexOf('/');
      if (slash >= 0) value = value.substring(0, slash);
      return value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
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
      '无法连接 GitHub 检查更新。国内网络可能访问受限，请临时开启代理（系统代理）后重试，'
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

  /// Windows：解压新包到 updates 目录并启动后台替换脚本，然后退出当前进程。
  /// 脚本会等待本进程退出 → 覆盖安装目录文件 → 重新启动 `kekys.exe`。
  /// 该方法正常情况下不会返回（进程已退出）；出错时抛 [UpdateException]。
  static Future<void> applyWindowsUpdate(UpdateInfo info, File archive) async {
    if (!Platform.isWindows) {
      throw const UpdateException('只有 Windows 版本使用这套替换流程。');
    }
    final installDir = File(Platform.resolvedExecutable).parent.path;
    final sep = Platform.pathSeparator;

    // 1) 先确认安装目录可写，避免退出后才发现没权限（换位置重试即可）。
    final probe = File('$installDir$sep.kekys_update_probe');
    try {
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
    } catch (_) {
      throw UpdateException(
        '软件所在目录不可写：$installDir。请把整个软件文件夹移到可写位置（例如 D:\\kekys）后再更新。',
      );
    }

    // 2) 清掉之前残留的 apply 目录，解压新包。
    final work = Directory(
      '${archive.parent.path}${sep}apply_v${info.version}_${DateTime.now().millisecondsSinceEpoch}',
    );
    final extract = Directory('${work.path}${sep}app');
    await extract.create(recursive: true);
    ProcessResult tar;
    try {
      tar = await Process.run('tar.exe', [
        '-xf',
        archive.path,
        '-C',
        extract.path,
      ]).timeout(const Duration(seconds: 90));
    } catch (e) {
      throw UpdateException('解压更新包失败：$e');
    }
    if (tar.exitCode != 0) {
      throw UpdateException(
        '解压更新包失败（tar.exe 退出码 ${tar.exitCode}）。请到发布页手动下载新版 zip 解压覆盖。',
      );
    }
    final newExe = File('${extract.path}${sep}kekys.exe');
    if (!await newExe.exists()) {
      throw const UpdateException('更新包内容异常（缺少 kekys.exe），已终止更新。');
    }

    // 3) 生成隐藏运行的 PowerShell 替换脚本（UTF-8 BOM，兼容中文路径）。
    final logFile = '${work.path}${sep}update.log';
    final script = File('${work.path}${sep}apply_update.ps1');
    await script.writeAsString(
      buildWindowsApplyScript(
        pid: pid,
        srcDir: extract.path,
        dstDir: installDir,
        exePath: Platform.resolvedExecutable,
        logPath: logFile,
      ),
      flush: true,
    );

    // 4) 保存窗口状态并日志落盘，启动独立脚本后退出当前进程。
    try {
      await WindowMemory.saveNow();
    } catch (_) {}
    AppLog.i(
      'update',
      '准备安装 v${info.version}：脚本=${script.path}，安装目录=$installDir',
    );
    await Process.start(
      'powershell.exe',
      [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-File',
        script.path,
      ],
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