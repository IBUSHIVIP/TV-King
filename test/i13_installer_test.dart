import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kekys/core/app_info.dart';
import 'package:kekys/core/app_paths.dart';
import 'package:kekys/core/updater.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  final sep = Platform.pathSeparator;

  group('I13 Windows 安装版数据目录', () {
    setUp(AppPaths.resetForTest);
    tearDown(AppPaths.resetForTest);

    test('纯函数：数据目录固定在安装目录下，并清理末尾分隔符', () {
      expect(
        AppPaths.windowsDataDirFor('D:${sep}TV King$sep'),
        'D:${sep}TV King${sep}TVKingData',
      );
      expect(
        AppPaths.windowsDataDirFor('D:${sep}TV King$sep$sep'),
        'D:${sep}TV King${sep}TVKingData',
      );
      expect(
        AppPaths.windowsExePathFor('D:${sep}TV King$sep'),
        'D:${sep}TV King${sep}kekys.exe',
      );
      expect(
        windowsInstallDirFromExe(
          'C:${sep}Users${sep}someone${sep}AppData${sep}Local'
          '${sep}Programs${sep}TVKing${sep}kekys.exe',
        ),
        'C:${sep}Users${sep}someone${sep}AppData${sep}Local'
        '${sep}Programs${sep}TVKing',
      );
    });

    test('初始化在安装目录创建 TVKingData，并写入全部运行数据路径', () async {
      final root = await Directory.systemTemp.createTemp('tvking_i13_paths_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final installDir = '${root.path}${sep}TV King';
      AppPaths.resetForTest();

      final data = await AppPaths.init(installDir: installDir);

      expect(data, AppPaths.windowsDataDirFor(installDir));
      expect(AppPaths.installDir, installDir);
      expect(AppPaths.dataDir, data);
      expect(await Directory(data).exists(), isTrue);
      expect(AppPaths.logDir, startsWith('$data$sep'));
      expect(AppPaths.stateFile, '$data${sep}state.json');
      expect(AppPaths.windowFile, '$data${sep}window.json');
      expect(AppPaths.updatesDir, '$data${sep}updates');
      // 未传旧目录时不应去读真实用户目录。
      expect(AppPaths.migratedFiles, isEmpty);
    });

    test('首次迁移旧 %APPDATA% 数据：复制 state.json/window.json，不删除旧文件', () async {
      final root = await Directory.systemTemp.createTemp('tvking_i13_mig_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final installDir = '${root.path}${sep}TV King';
      final legacyDir = Directory('${root.path}${sep}legacy')..createSync();
      final stateSrc = File('${legacyDir.path}${sep}state.json')
        ..writeAsStringSync('{"settings":{"themeMode":"dark"}}');
      final windowSrc = File('${legacyDir.path}${sep}window.json')
        ..writeAsStringSync('{"width":1200,"height":760,"maximized":false}');
      final logSrc = File('${legacyDir.path}${sep}app.log')
        ..writeAsStringSync('legacy log');
      AppPaths.resetForTest();

      final data = await AppPaths.init(
        installDir: installDir,
        legacyDataDir: legacyDir.path,
      );

      final stateDst = File('$data${sep}state.json');
      final windowDst = File('$data${sep}window.json');
      expect(await stateDst.readAsString(), await stateSrc.readAsString());
      expect(await windowDst.readAsString(), await windowSrc.readAsString());
      // 旧日志不搬（新版本从 TVKingData\logs 重新开始写），旧文件都还在。
      expect(File('$data${sep}app.log').existsSync(), isFalse);
      expect(await stateSrc.exists(), isTrue);
      expect(await windowSrc.exists(), isTrue);
      expect(await logSrc.exists(), isTrue);
      expect(AppPaths.migratedFiles, ['state.json', 'window.json']);
    });

    test('迁移不覆盖新目录已有文件；旧目录缺失文件时忽略', () async {
      final root = await Directory.systemTemp.createTemp('tvking_i13_keep_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final installDir = '${root.path}${sep}TV King';
      final legacyDir = Directory('${root.path}${sep}legacy')..createSync();
      File('${legacyDir.path}${sep}state.json')
          .writeAsStringSync('{"from":"legacy"}');
      File('${legacyDir.path}${sep}window.json')
          .writeAsStringSync('{"from":"legacy-window"}');

      final dataDir = Directory('$installDir${sep}TVKingData')
          ..createSync(recursive: true);
      final existing = File('${dataDir.path}${sep}state.json')
        ..writeAsStringSync('{"from":"new"}');
      AppPaths.resetForTest();

      await AppPaths.init(
        installDir: installDir,
        legacyDataDir: legacyDir.path,
      );

      expect(await existing.readAsString(), '{"from":"new"}');
      expect(
        await File('${dataDir.path}${sep}window.json').readAsString(),
        '{"from":"legacy-window"}',
      );
      expect(AppPaths.migratedFiles, ['window.json']);

      // 旧目录根本不存在也不应抛错。
      AppPaths.resetForTest();
      await AppPaths.init(
        installDir: installDir,
        legacyDataDir: '${root.path}${sep}missing-legacy',
      );
      expect(AppPaths.migratedFiles, isEmpty);
    });
  });

  group('I13 安装包脚本与工作流一致性', () {
    test('Inno Setup 脚本满足安装路径/自启动/原地升级/数据目录约束', () {
      final iss = _read('windows/installer/TVKing.iss');
      expect(iss, contains(r'DefaultDirName={localappdata}\Programs\TVKing'));
      expect(iss, contains('DisableDirPage=no'), reason: '保留选择安装路径的向导页');
      expect(iss, contains('PrivilegesRequired=lowest'));
      expect(iss, contains('UsePreviousTasks=yes'));
      expect(iss, contains('RestartApplications=no'));
      expect(iss, contains('Name: "desktopicon"'));
      expect(iss, contains('Name: "autostart"'));
      // 自启动默认不勾选，由用户选择。
      final autostartLine = iss
          .split('\n')
          .firstWhere((l) => l.contains('Name: "autostart"'));
      expect(autostartLine, contains('unchecked'));
      // 开机自启动写 HKCU Run，卸载清理。
      expect(iss, contains(r'Root: HKCU;'));
      expect(iss, contains(r'Software\Microsoft\Windows\CurrentVersion\Run'));
      expect(iss, contains('uninsdeletevalue'));
      // 数据目录在安装目录下（独立于 Flutter 运行时的 data）；文件列表不包含 TVKingData。
      expect(iss, contains(r'Name: "{app}\TVKingData"'));
      expect(AppPaths.dataFolderName, 'TVKingData');
      expect(AppPaths.dataFolderName, isNot('data'));
      expect(
        iss,
        contains(
          r'Source: "..\..\build\windows\x64\runner\Release\*"; '
          r'DestDir: "{app}"',
        ),
      );
      // 静默升级完成后自动拉起新版。
      expect(iss, contains('Flags: nowait postinstall'));
      // 中文安装界面与固定资产名。
      expect(iss, contains('ChineseSimplified.isl'));
      expect(File('windows/installer/ChineseSimplified.isl').existsSync(), isTrue);
      expect(iss, contains('OutputBaseFilename=TVKing-Setup-v{#AppVersion}'));
      // 不再保留旧便携版资产名。
      expect(iss, isNot(contains('TVKing-win-x64')));
    });

    test('GitHub Actions 使用 Inno Setup 构建并发布安装包', () {
      final yml = _read('.github/workflows/windows-release.yml');
      expect(yml, contains('TVKing-Setup-v'));
      expect(yml, contains(r'windows\installer\TVKing.iss'));
      expect(yml, contains('ISCC.exe'));
      expect(yml, contains('ASSET_SHA256'));
      expect(yml, contains('kekys-android-v'));
      expect(yml, isNot(contains('windows\\launcher')));
      expect(yml, isNot(contains('csc.exe')));
      expect(yml, isNot(contains('/resource:')));
      expect(yml, isNot(contains('Build single-file portable exe')));
      expect(File('windows/launcher/TVKingLauncher.cs').existsSync(), isFalse);
    });

    test('版本号在 pubspec、应用信息与安装脚本默认值中保持同步', () {
      final pubspec = _read('pubspec.yaml');
      expect(kAppVersion, '1.5.3');
      expect(kAppBuild, '13');
      expect(pubspec, contains('version: $kAppVersion+$kAppBuild'));
      final iss = _read('windows/installer/TVKing.iss');
      expect(iss, contains('#define AppVersion "$kAppVersion"'));
    });
  });
}