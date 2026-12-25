import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:kekys/ui/theme.dart';
import 'package:kekys/ui/widgets/player_controls.dart';

PlayerControlBar _bar({
  bool playing = true,
  bool canNext = true,
  bool fullscreen = false,
  double volume = 80,
  int positionMs = 65000,
  int durationMs = 3600000,
  void Function()? onPlayPause,
  void Function()? onSeekBack,
  void Function()? onSeekForward,
  void Function()? onMute,
  void Function()? onSpeed,
  void Function()? onNext,
  void Function()? onPicker,
  void Function()? onFullscreen,
}) {
  return PlayerControlBar(
    playing: playing,
    positionMs: positionMs,
    durationMs: durationMs,
    volume: volume,
    speedLabel: '1.0x',
    canNext: canNext,
    fullscreen: fullscreen,
    onPlayPause: onPlayPause ?? () {},
    onSeekStart: (_) {},
    onSeekChanged: (_) {},
    onSeekEnd: (_) {},
    onSeekBackward: onSeekBack ?? () {},
    onSeekForward: onSeekForward ?? () {},
    onVolumeChanged: (_) {},
    onToggleMute: onMute ?? () {},
    onCycleSpeed: onSpeed ?? () {},
    onNextEpisode: onNext ?? () {},
    onOpenPicker: onPicker ?? () {},
    onToggleFullscreen: onFullscreen ?? () {},
  );
}

Future<void> _pump(WidgetTester tester, Widget child, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: child),
      ),
    ),
  );
}

void main() {
  test('I8 圆角矩形刻度：卡片 16 / 控件 12 / 浮层 20 / 底部面板 24', () {
    expect(KekysSpace.radiusCard, 16);
    expect(KekysSpace.radiusControl, 12);
    expect(KekysSpace.radiusPanel, 20);
    expect(KekysSpace.radiusSheet, 24);
  });

  group('I8 播放控制栏 PlayerControlBar', () {
    testWidgets('宽屏两行布局：播放/暂停、±10秒、倍速、下一集、线路/全屏回调齐全', (
      tester,
    ) async {
      var play = 0, back = 0, forward = 0, mute = 0, speed = 0;
      var next = 0, picker = 0, fullscreen = 0;
      await _pump(
        tester,
        SizedBox(
          width: 760,
          child: _bar(
            onPlayPause: () => play++,
            onSeekBack: () => back++,
            onSeekForward: () => forward++,
            onMute: () => mute++,
            onSpeed: () => speed++,
            onNext: () => next++,
            onPicker: () => picker++,
            onFullscreen: () => fullscreen++,
          ),
        ),
        const Size(900, 500),
      );
      expect(tester.takeException(), isNull);
      // 时间显示与进度/音量两条 Slider。
      expect(find.text('01:05'), findsOneWidget);
      expect(find.text('1:00:00'), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(2));
      expect(find.bySemanticsLabel('播放进度'), findsOneWidget);
      expect(find.bySemanticsLabel('音量'), findsOneWidget);
      expect(find.text('线路 / 选集'), findsOneWidget);
      expect(find.text('下一集'), findsOneWidget);

      for (final tooltip in [
        '暂停（空格）',
        '快退 10 秒（←）',
        '快进 10 秒（→）',
        '全屏（F）',
        '静音（M）',
        '切换倍速（当前 1.0x）',
        '下一集（N）',
        '换线路 / 选集',
      ]) {
        await tester.tap(find.byTooltip(tooltip));
        await tester.pump();
      }
      expect([play, back, forward, mute, speed, next, picker, fullscreen],
          [1, 1, 1, 1, 1, 1, 1, 1]);
    });

    testWidgets('窄屏 320 宽自动折成三行且不溢出；暂停态显示播放按钮', (tester) async {
      await _pump(
        tester,
        SizedBox(width: 320, child: _bar(playing: false, volume: 0)),
        const Size(360, 640),
      );
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('播放（空格）'), findsOneWidget);
      expect(find.text('01:05'), findsOneWidget);
      expect(find.text('1:00:00'), findsOneWidget);
    });

    testWidgets('末集隐藏下一集；全屏态显示退出全屏；无时长时进度条禁用', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 760,
          child: _bar(
            canNext: false,
            fullscreen: true,
            durationMs: 0,
            positionMs: 0,
          ),
        ),
        const Size(900, 500),
      );
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('下一集（N）'), findsNothing);
      expect(find.byTooltip('退出全屏（Esc）'), findsOneWidget);
      final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
      expect(sliders.first.onChanged, isNull);
    });
  });
}