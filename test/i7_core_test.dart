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
    {"name": "kekys-win-x64-v1.3.0.zip", "browser_download_url": "https://example.com/legacy.zip", "size": 32000000},
    {"name": "TVKing-win-x64-v1.3.0.exe", "browser_download_url": "https://example.com/portable.exe", "size": 36000000},
    {"name": "TVKing-Setup-v1.2.0.exe", "browser_download_url": "https://example.com/old-setup.exe", "size": 30000000},
    {"name": "TVKing-Setup-v1.3.0.exe", "browser_download_url": "https://example.com/TVKing-Setup.exe", "size": 41000000},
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
    test('Windows 端只挑安装版 Setup exe，忽略旧 zip、旧便携 exe 与其它资产', () {
      final info = parseLatestRelease(_sampleRelease(), platform: 'windows');
      expect(info, isNotNull);
      expect(info!.version, '1.3.0');
      expect(info.tag, 'v1.3.0');
      expect(info.assetName, 'TVKing-Setup-v1.3.0.exe');
      expect(info.downloadUrl, 'https://example.com/TVKing-Setup.exe');
      expect(info.sizeBytes, 41000000);
      expect(info.notes, contains('本轮内容'));
      expect(info.releasePageUrl, contains('/releases/tag/v1.3.0'));
    });

    test('只有旧 zip 或旧便携 exe、没有安装包时，Windows 端返回 null', () {
      final json = _sampleRelease();
      (json['assets'] as List).removeWhere(
        (e) => (e as Map)['name'].toString().startsWith('TVKing-Setup-'),
      );
      expect(parseLatestRelease(json, platform: 'windows'), isNull);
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
        (e) => (e as Map)['name'].toString().startsWith('TVKing-Setup-'),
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

  group('Windows 安装包校验', () {
    test('体积 ≥1MB 且以 MZ 开头才视为有效 exe', () async {
      final dir = await Directory.systemTemp.createTemp('kekys_i13_exe_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final good = File('${dir.path}${Platform.pathSeparator}good.exe');
      await good.writeAsBytes([
        0x4D, 0x5A,
        ...List<int>.filled(kMinWindowsInstallerBytes, 0),
      ]);
      expect(await looksLikeWindowsExecutable(good), isTrue);

      final notMz = File('${dir.path}${Platform.pathSeparator}notmz.exe');
      await notMz.writeAsBytes([
        0x3C, 0x68,
        ...List<int>.filled(kMinWindowsInstallerBytes, 0),
      ]);
      expect(await looksLikeWindowsExecutable(notMz), isFalse);

      final tooSmall = File('${dir.path}${Platform.pathSeparator}small.exe');
      await tooSmall.writeAsBytes([0x4D, 0x5A, 0x00]);
      expect(await looksLikeWindowsExecutable(tooSmall), isFalse);

      expect(
        await looksLikeWindowsExecutable(
          File('${dir.path}${Platform.pathSeparator}missing.exe'),
        ),
        isFalse,
      );
    });

    test('静默安装参数覆盖原安装目录', () {
      final args = windowsInstallerArgs(r'D:\Apps\TV King');
      expect(args, contains('/VERYSILENT'));
      expect(args, contains('/SUPPRESSMSGBOXES'));
      expect(args, contains('/NORESTART'));
      expect(args.last, r'/DIR=D:\Apps\TV King');
    });
  });
}