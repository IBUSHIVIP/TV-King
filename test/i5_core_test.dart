import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kekys/core/app_log.dart';
import 'package:kekys/core/network_check.dart';
import 'package:kekys/core/window_memory.dart';

void main() {
  group('出口 IP 自检解析', () {
    test('ipip 文本：国内 IP 解析并判定为 domestic', () {
      final loc = parseIpipText('当前 IP：111.26.215.21  来自于：中国 吉林 长春  移动\n');
      expect(loc, isNotNull);
      expect(loc!.ip, '111.26.215.21');
      expect(loc.regions, ['中国', '吉林', '长春', '移动']);
      expect(loc.locationLabel, '中国 吉林 长春 移动');
      expect(classifyRegions(loc.regions), EgressStatus.domestic);
    });

    test('ipip 文本：境外 IP 判定为 foreign', () {
      final loc = parseIpipText('当前 IP：104.28.1.1  来自于：美国 加利福尼亚 洛杉矶');
      expect(loc, isNotNull);
      expect(classifyRegions(loc!.regions), EgressStatus.foreign);
    });

    test('港澳台也算境外（哪怕一级归属是中国）', () {
      expect(classifyRegions(['中国', '香港']), EgressStatus.foreign);
      expect(classifyRegions(['中国', '台湾', '台北']), EgressStatus.foreign);
      expect(classifyRegions(['中国', '澳门']), EgressStatus.foreign);
    });

    test('ipip JSON 解析', () {
      const body =
          '{"ret":"ok","data":{"ip":"111.26.215.21","location":["中国","吉林","长春","","移动"]}}';
      final loc = parseIpipJson(body);
      expect(loc, isNotNull);
      expect(loc!.ip, '111.26.215.21');
      expect(loc.regions, ['中国', '吉林', '长春', '移动']);
      expect(classifyRegions(loc.regions), EgressStatus.domestic);
    });

    test('无法解析的文本返回 null', () {
      expect(parseIpipText('<html>blocked</html>'), isNull);
      expect(parseIpipJson('not json'), isNull);
      expect(classifyRegions(const []), EgressStatus.unknown);
    });
  });

  group('窗口位置记忆', () {
    test('JSON 往返与非法字段', () {
      const g = WindowGeometry(
        left: 120,
        top: 80,
        width: 1380,
        height: 880,
        maximized: false,
      );
      final parsed = WindowGeometry.tryParse(g.toJson());
      expect(parsed, g);
      expect(
        WindowGeometry.tryParse({'left': 1, 'top': 2}),
        isNull,
      );
      expect(WindowGeometry.tryParse('oops'), isNull);
    });

    test('过小视为无效', () {
      const small = WindowGeometry(
        left: 0,
        top: 0,
        width: 300,
        height: 200,
        maximized: false,
      );
      expect(small.isSane, isFalse);
    });

    test('换到小屏后尺寸与位置都被夹回工作区', () {
      const g = WindowGeometry(
        left: 2000,
        top: 100,
        width: 1600,
        height: 1000,
        maximized: false,
      );
      final fitted = g.clampedTo(
        workLeft: 0,
        workTop: 0,
        workWidth: 1280,
        workHeight: 720,
      );
      expect(fitted.width, 1280);
      expect(fitted.height, 720);
      expect(fitted.left, 0);
      expect(fitted.top, 0);
    });

    test('工作区带偏移（副屏）时不会跑到主屏外', () {
      const g = WindowGeometry(
        left: -500,
        top: 10,
        width: 1200,
        height: 800,
        maximized: true,
      );
      final fitted = g.clampedTo(
        workLeft: 0,
        workTop: 40,
        workWidth: 1920,
        workHeight: 1040,
      );
      expect(fitted.left, 0);
      expect(fitted.top, 40);
      expect(fitted.width, 1200);
      expect(fitted.height, 800);
      expect(fitted.maximized, isTrue);
    });

    test('正常范围内的位置保持不变', () {
      const g = WindowGeometry(
        left: 60,
        top: 40,
        width: 1380,
        height: 880,
        maximized: false,
      );
      final fitted = g.clampedTo(
        workLeft: 0,
        workTop: 0,
        workWidth: 1920,
        workHeight: 1040,
      );
      expect(fitted, g);
    });
  });

  group('日志落盘', () {
    test('写入、级别标记与超限轮转', () {
      final dir = Directory.systemTemp.createTempSync('kekys_log_test_');
      try {
        AppLog.init(dir: dir.path, maxBytes: 300);
        AppLog.i('test', '第一行日志');
        final f = File('${dir.path}${Platform.pathSeparator}app.log');
        expect(f.existsSync(), isTrue);
        final content = f.readAsStringSync();
        expect(content, contains('[INFO] [test] 第一行日志'));

        // 写超 300 字节后触发轮转：app.log → app.1.log
        for (var i = 0; i < 12; i++) {
          AppLog.w('test', '填充日志行 $i 用于触发文件轮转');
        }
        final rotated =
            File('${dir.path}${Platform.pathSeparator}app.1.log');
        expect(rotated.existsSync(), isTrue);
        expect(f.existsSync(), isTrue);
        expect(AppLog.dirPath, dir.path);
        expect(AppLog.filePath, f.path);
      } finally {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });
  });
}