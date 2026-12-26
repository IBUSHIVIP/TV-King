import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kekys/core/updater.dart';

UpdateInfo _info({String version = '1.5.1'}) => UpdateInfo(
  version: version,
  tag: 'v$version',
  notes: '',
  assetName: 'TVKing-win-x64-v$version.exe',
  downloadUrl: 'https://example.com/TVKing-win-x64-v$version.exe',
  sizeBytes: kMinWindowsPortableBytes + 16,
  releasePageUrl: 'https://example.com/release',
);

File _fakeExe(String path, int marker) {
  final dir = Directory(File(path).parent.path);
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final bytes = Uint8List(kMinWindowsPortableBytes + 16);
  bytes[0] = 0x4D; // MZ
  bytes[1] = 0x5A;
  bytes[2] = marker;
  bytes[bytes.length - 1] = marker;
  return File(path)..writeAsBytesSync(bytes);
}

List<String> _leftovers(Directory dir) => dir
    .listSync()
    .map((e) => e.path.split(Platform.pathSeparator).last)
    .where((name) => name.startsWith('.tvking-'))
    .toList();

void main() {
  group('I11 入口单文件命名', () {
    test('默认版本命名的入口替换为新资产名', () {
      expect(
        portableLauncherTargetName(
          'TVKing-win-x64-v1.4.0.exe',
          'TVKing-win-x64-v1.5.1.exe',
        ),
        'TVKing-win-x64-v1.5.1.exe',
      );
      expect(
        portableLauncherTargetName(
          'tvking-win-x64-v1.5.0.exe',
          'TVKing-win-x64-v1.5.1.exe',
        ),
        'TVKing-win-x64-v1.5.1.exe',
      );
    });

    test('自定义文件名保持不变（只更新内容）', () {
      expect(
        portableLauncherTargetName('TV King.exe', 'TVKing-win-x64-v1.5.1.exe'),
        'TV King.exe',
      );
      expect(
        isDefaultPortableLauncherName('TVKing-win-x64-v1.5.1.exe'),
        isTrue,
      );
      expect(isDefaultPortableLauncherName('TVKing.exe'), isFalse);
      expect(isDefaultPortableLauncherName('TVKing-win-x64-v1.5.1.zip'), isFalse);
    });
  });

  group('I11 同步替换入口 exe', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('tvking_i11_sync_'));
    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('默认桌面文件：旧 v1.4.0 被替换为 v1.5.1，无临时/备份残留', () async {
      final oldEntry = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}TVKing-win-x64-v1.4.0.exe',
        11,
      );
      final downloaded = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}updates${Platform.pathSeparator}TVKing-win-x64-v1.5.1.exe',
        22,
      );
      final result = await syncPortableLauncherFile(
        downloaded: downloaded,
        entryPath: oldEntry.path,
        info: _info(),
      );
      expect(result, isNotNull);
      final target = File(result!);
      expect(target.path, endsWith('TVKing-win-x64-v1.5.1.exe'));
      expect(target.existsSync(), isTrue);
      expect(target.lengthSync(), downloaded.lengthSync());
      expect(target.readAsBytesSync()[2], 22);
      expect(oldEntry.existsSync(), isFalse);
      expect(_leftovers(tmp), isEmpty);
      expect(downloaded.existsSync(), isTrue);
    });

    test('目标名已存在：覆盖为新内容并移除旧版本文件', () async {
      final oldEntry = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}TVKing-win-x64-v1.4.0.exe',
        11,
      );
      final existingTarget = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}TVKing-win-x64-v1.5.1.exe',
        33,
      );
      final downloaded = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}updates${Platform.pathSeparator}TVKing-win-x64-v1.5.1.exe',
        44,
      );
      final result = await syncPortableLauncherFile(
        downloaded: downloaded,
        entryPath: oldEntry.path,
        info: _info(),
      );
      expect(result, existingTarget.path);
      expect(existingTarget.readAsBytesSync()[2], 44);
      expect(oldEntry.existsSync(), isFalse);
      expect(_leftovers(tmp), isEmpty);
    });

    test('自定义命名：保留原名并更新内容', () async {
      final custom = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}我的电视.exe',
        55,
      );
      final downloaded = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}updates${Platform.pathSeparator}TVKing-win-x64-v1.5.1.exe',
        66,
      );
      final result = await syncPortableLauncherFile(
        downloaded: downloaded,
        entryPath: custom.path,
        info: _info(),
      );
      expect(result, custom.path);
      expect(custom.existsSync(), isTrue);
      expect(custom.readAsBytesSync()[2], 66);
      expect(
        File('${tmp.path}${Platform.pathSeparator}TVKing-win-x64-v1.5.1.exe')
            .existsSync(),
        isFalse,
      );
      expect(_leftovers(tmp), isEmpty);
    });

    test('下载文件无效时回滚：原入口保持原样，不残留临时文件', () async {
      final oldEntry = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}TVKing-win-x64-v1.4.0.exe',
        77,
      );
      final bad = File(
        '${tmp.path}${Platform.pathSeparator}updates${Platform.pathSeparator}TVKing-win-x64-v1.5.1.exe',
      );
      bad.parent.createSync(recursive: true);
      bad.writeAsBytesSync([0x4D, 0x5A, 1, 2, 3]);

      final result = await syncPortableLauncherFile(
        downloaded: bad,
        entryPath: oldEntry.path,
        info: _info(),
      );
      expect(result, isNull);
      expect(oldEntry.existsSync(), isTrue);
      expect(oldEntry.readAsBytesSync()[2], 77);
      expect(_leftovers(tmp), isEmpty);
    });

    test('入口文件不存在时返回 null，不创建新文件', () async {
      final downloaded = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}updates${Platform.pathSeparator}TVKing-win-x64-v1.5.1.exe',
        88,
      );
      final missing = '${tmp.path}${Platform.pathSeparator}TVKing-win-x64-v1.4.0.exe';
      final result = await syncPortableLauncherFile(
        downloaded: downloaded,
        entryPath: missing,
        info: _info(),
      );
      expect(result, isNull);
      expect(File(missing).existsSync(), isFalse);
    });

    test('重复同步同版本幂等', () async {
      final entry = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}TVKing-win-x64-v1.5.1.exe',
        99,
      );
      final downloaded = _fakeExe(
        '${tmp.path}${Platform.pathSeparator}updates${Platform.pathSeparator}TVKing-win-x64-v1.5.1.exe',
        100,
      );
      final result = await syncPortableLauncherFile(
        downloaded: downloaded,
        entryPath: entry.path,
        info: _info(),
      );
      expect(result, entry.path);
      expect(entry.readAsBytesSync()[2], 100);
      expect(_leftovers(tmp), isEmpty);
    });
  });
}