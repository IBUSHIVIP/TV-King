import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kekys/core/local_store.dart';
import 'package:kekys/core/updater.dart';

Map<String, dynamic> _sampleRelease({String tag = 'v1.3.0'}) {
  return jsonDecode('''
{
  "tag_name": "$tag",
  "html_url": "https://github.com/IBUSHIVIP/TV-King/releases/tag/$tag",
  "body": "**本轮内容**\\n- 修复若干问题\\n- 界面优化",
  "assets": [
    {"name": "kekys-android-v9.9.9.apk", "browser_download_url": "https://example.com/old.apk", "size": 10},
    {"name": "kekys-win-x64-v1.3.0.zip", "browser_download_url": "https://example.com/win.zip", "size": 32000000},
    {"name": "kekys-android-v1.3.0.apk", "browser_download_url": "https://example.com/android.apk", "size": 92000000},
    {"name": "source-code.zip", "browser_download_url": "https://example.com/source.zip", "size": 1}
  ]
}
''') as Map<String, dynamic>;
}

void main() {
  group('版本号比较', () {
    test('数字段逐位比较，带不带 v 等价，缺位按 0', () {
      expect(compareVersions('1.2.0', '1.1.0'), greaterThan(0));
      expect(compareVersions('v1.2.0', '1.2.0'), 0);
      expect(compareVersions('1.1.0', '1.2.0'), lessThan(0));
      expect(compareVersions('1.2', '1.2.0'), 0);
      expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
      expect(compareVersions('2.0.0', '1.99.99'), greaterThan(0));
    });

    test('预发布后缀不参与数字比较', () {
      expect(compareVersions('1.2.0-beta.1', '1.2.0'), 0);
      expect(compareVersions('1.2.1-rc1', '1.2.0'), greaterThan(0));
    });
  });

  group('解析 GitHub Release', () {
    test('Windows 端只挑 exe 便携 zip', () {
      final info = parseLatestRelease(_sampleRelease(), platform: 'windows');
      expect(info, isNotNull);
      expect(info!.version, '1.3.0');
      expect(info.tag, 'v1.3.0');
      expect(info.assetName, 'kekys-win-x64-v1.3.0.zip');
      expect(info.downloadUrl, 'https://example.com/win.zip');
      expect(info.sizeBytes, 32000000);
      expect(info.notes, contains('本轮内容'));
      expect(info.releasePageUrl, contains('/releases/tag/v1.3.0'));
    });

    test('Android 端只挑 apk，且优先版本号匹配的资产', () {
      final info = parseLatestRelease(_sampleRelease(), platform: 'android');
      expect(info, isNotNull);
      expect(info!.assetName, 'kekys-android-v1.3.0.apk');
      expect(info.downloadUrl, 'https://example.com/android.apk');
      expect(info.sizeBytes, 92000000);
    });

    test('找不到对应平台资产或未知平台返回 null', () {
      final json = _sampleRelease();
      (json['assets'] as List).removeWhere(
        (e) => (e as Map)['name'].toString().contains('win'),
      );
      expect(parseLatestRelease(json, platform: 'windows'), isNull);
      expect(parseLatestRelease(_sampleRelease(), platform: 'linux'), isNull);
      expect(parseLatestRelease({'tag_name': ''}, platform: 'windows'), isNull);
    });

    test('大小格式化', () {
      expect(formatBytes(0), '大小未知');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(32 * 1024 * 1024), '32.0 MB');
      expect(formatBytes(1080 * 1024), '1.1 MB');
      expect(formatBytes(2 * 1024 * 1024 * 1024), '2.0 GB');
    });
  });

  group('主题外观设置（LocalStore）', () {
    test('默认跟随系统；切换后落盘、重启仍在，并通知监听者', () async {
      final dir = await Directory.systemTemp.createTemp('kekys_i7_theme_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final store = await LocalStore.init(dir: dir.path);
      expect(store.themeMode, LocalStore.themeSystem);

      var notified = 0;
      store.addListener(() => notified++);
      store.setThemeMode(LocalStore.themeDark);
      expect(store.themeMode, LocalStore.themeDark);
      expect(notified, 1);
      // 重复设置同一值不重复通知
      store.setThemeMode(LocalStore.themeDark);
      expect(notified, 1);
      // 非法值忽略
      store.setThemeMode('rainbow');
      expect(store.themeMode, LocalStore.themeDark);
      expect(notified, 1);

      await store.flush();
      final reloaded = await LocalStore.init(dir: dir.path);
      expect(reloaded.themeMode, LocalStore.themeDark);

      reloaded.setThemeMode(LocalStore.themeLight);
      expect(notified, 1);
      expect(reloaded.themeMode, LocalStore.themeLight);
      await reloaded.flush();
      final third = await LocalStore.init(dir: dir.path);
      expect(third.themeMode, LocalStore.themeLight);
    });

    test('旧版 state.json 没有 themeMode 字段时回退为 system', () async {
      final dir = await Directory.systemTemp.createTemp('kekys_i7_legacy_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final file = File('${dir.path}${Platform.pathSeparator}kekys${Platform.pathSeparator}state.json');
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({
        'settings': {'rate': 1.25, 'volume': 60},
      }));
      final store = await LocalStore.init(dir: dir.path);
      expect(store.themeMode, LocalStore.themeSystem);
      expect(store.rate, 1.25);
      expect(store.volume, 60);
    });
  });

  group('Windows 静默替换脚本', () {
    test('带 BOM、等待旧进程、覆盖复制并重启，路径中的单引号正确转义', () {
      final script = buildWindowsApplyScript(
        pid: 4321,
        srcDir: r"C:\Users\O'Brien\AppData\Local\Temp\kekys\extract",
        dstDir: r"D:\我的软件\kekys",
        exePath: r"D:\我的软件\kekys\kekys.exe",
        logPath: r"C:\Users\O'Brien\AppData\Local\Temp\kekys\update.log",
      );
      expect(script.startsWith('\uFEFF'), isTrue);
      expect(script, contains(r'$pidToWait = 4321'));
      expect(script, contains(r'Get-Process -Id $pidToWait'));
      expect(script, contains(r"C:\Users\O''Brien\AppData\Local\Temp\kekys\extract"));
      expect(script, contains(r"Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force"));
      expect(script, contains(r'Start-Process -FilePath $exe -WorkingDirectory $dst'));
      // 大括号配对，脚本结构完整
      var depth = 0;
      for (final r in script.runes) {
        if (r == 0x7B) depth++;
        if (r == 0x7D) depth--;
        expect(depth, greaterThanOrEqualTo(0));
      }
      expect(depth, 0);
    });
  });
}