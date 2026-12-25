import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'app_log.dart';

/// 窗口位置 / 尺寸（单位：屏幕像素）。
class WindowGeometry {
  const WindowGeometry({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.maximized,
  });

  final int left;
  final int top;
  final int width;
  final int height;
  final bool maximized;

  static const int minWidth = 900;
  static const int minHeight = 560;

  bool get isSane =>
      width >= minWidth &&
      height >= minHeight &&
      width <= 16384 &&
      height <= 16384 &&
      left.abs() <= 32768 &&
      top.abs() <= 32768;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'left': left,
    'top': top,
    'width': width,
    'height': height,
    'maximized': maximized,
  };

  /// 从 JSON 解析；字段缺失或类型不对时返回 null。
  static WindowGeometry? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final m = raw.cast<String, dynamic>();
    int? read(String key) => (m[key] as num?)?.toInt();
    final l = read('left');
    final t = read('top');
    final w = read('width');
    final h = read('height');
    if (l == null || t == null || w == null || h == null) return null;
    return WindowGeometry(
      left: l,
      top: t,
      width: w,
      height: h,
      maximized: m['maximized'] == true,
    );
  }

  /// 把窗口限制在某个显示器的工作区内（换显示器 / 分辨率变化后防止窗口跑到屏幕外）。
  WindowGeometry clampedTo({
    required int workLeft,
    required int workTop,
    required int workWidth,
    required int workHeight,
  }) {
    var w = width < minWidth ? minWidth : width;
    if (w > workWidth) w = workWidth;
    var h = height < minHeight ? minHeight : height;
    if (h > workHeight) h = workHeight;

    final maxLeft = workLeft + workWidth - w;
    final maxTop = workTop + workHeight - h;
    var l = left;
    if (l > maxLeft) l = maxLeft;
    if (l < workLeft) l = workLeft;
    var t = top;
    if (t > maxTop) t = maxTop;
    if (t < workTop) t = workTop;

    return WindowGeometry(
      left: l,
      top: t,
      width: w,
      height: h,
      maximized: maximized,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WindowGeometry &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height &&
      other.maximized == maximized;

  @override
  int get hashCode => Object.hash(left, top, width, height, maximized);

  @override
  String toString() =>
      'WindowGeometry($left,$top ${width}x$height, maximized=$maximized)';
}

/// 记住窗口位置 / 大小 / 是否最大化，下次启动恢复。
///
/// 仅 Windows 生效：用 dart:ffi 直接调用 user32.dll（不引入第三方插件），
/// 存储文件：`%APPDATA%\kekys\window.json`。
class WindowMemory {
  WindowMemory._();

  static const String _className = 'FLUTTER_RUNNER_WIN32_WINDOW';

  static Timer? _timer;
  static Timer? _debounce;
  static WindowGeometry? _lastSaved;
  static int _hwnd = 0;
  static const bool _readOnly = false;

  // 播放页沉浸全屏（无边框覆盖当前显示器）；退出时恢复原样式与位置。
  static bool _fullscreen = false;
  static int _savedStyle = 0;
  static int _savedLeft = 0;
  static int _savedTop = 0;
  static int _savedWidth = 0;
  static int _savedHeight = 0;
  static bool _savedMaximized = false;

  /// 当前是否处于播放页全屏（全屏期间的窗口尺寸不写入 window.json）。
  static bool get isFullscreen => _fullscreen;

  /// 取当前 Flutter 窗口句柄（找不到返回 0）；供标题栏主题 / 播放全屏复用。
  static int currentWindowHandle() {
    if (!Platform.isWindows) return 0;
    if (_hwnd == 0) _hwnd = _findHwnd();
    return _hwnd;
  }

  /// 进入 / 退出 Windows 无边框全屏，返回操作后是否处于全屏。
  ///
  /// 逻辑：记录窗口样式与正常位置（含是否最大化）→ 去掉标题栏/边框并铺满当前显示器 →
  /// 退出时恢复样式与正常位置，之前是最大化则重新最大化。失败时保持原状态不变。
  static bool setFullscreen(bool value) {
    if (!Platform.isWindows) return false;
    if (value == _fullscreen) return _fullscreen;
    final api = _Win32.instance;
    if (api == null) return _fullscreen;
    final hwnd = currentWindowHandle();
    if (hwnd == 0) return _fullscreen;
    try {
      if (value) {
        final wp = calloc<_WINDOWPLACEMENT>();
        try {
          wp.ref.length = sizeOf<_WINDOWPLACEMENT>();
          if (api.getWindowPlacement(hwnd, wp) == 0) return _fullscreen;
          _savedLeft = wp.ref.normalLeft;
          _savedTop = wp.ref.normalTop;
          _savedWidth = wp.ref.normalRight - wp.ref.normalLeft;
          _savedHeight = wp.ref.normalBottom - wp.ref.normalTop;
          _savedMaximized = wp.ref.showCmd == 3; // SW_SHOWMAXIMIZED
        } finally {
          calloc.free(wp);
        }
        _savedStyle = api.getWindowLongPtr(hwnd, -16); // GWL_STYLE
        var ml = 0, mt = 0, mr = 1920, mb = 1080;
        final mon = api.monitorFromWindow(hwnd, 2); // MONITOR_DEFAULTTONEAREST
        if (mon != 0) {
          final mi = calloc<_MONITORINFO>();
          try {
            mi.ref.cbSize = sizeOf<_MONITORINFO>();
            if (api.getMonitorInfoW(mon, mi) != 0) {
              ml = mi.ref.monLeft;
              mt = mi.ref.monTop;
              mr = mi.ref.monRight;
              mb = mi.ref.monBottom;
            }
          } finally {
            calloc.free(mi);
          }
        }
        // 去掉标题栏 / 边框 / 系统菜单，保留可见等样式并补上 WS_POPUP。
        final popupStyle = ((_savedStyle & ~0x00CF0000) | 0x80000000) & 0xFFFFFFFF;
        api.setWindowLongPtr(hwnd, -16, popupStyle);
        api.setWindowPos(
          hwnd,
          0,
          ml,
          mt,
          mr - ml,
          mb - mt,
          0x0020 | 0x0004 | 0x0010, // SWP_FRAMECHANGED | SWP_NOZORDER | SWP_NOACTIVATE
        );
        _fullscreen = true;
        _debounce?.cancel();
        AppLog.i('window', '进入全屏 ${mr - ml}x${mb - mt}（原窗口 ${_savedWidth}x$_savedHeight）');
      } else {
        if (_savedStyle != 0) {
          api.setWindowLongPtr(hwnd, -16, _savedStyle);
        }
        api.setWindowPos(
          hwnd,
          0,
          _savedLeft,
          _savedTop,
          _savedWidth,
          _savedHeight,
          0x0020 | 0x0004 | 0x0010,
        );
        if (_savedMaximized) api.showWindow(hwnd, 3); // SW_SHOWMAXIMIZED
        _fullscreen = false;
        _debounce?.cancel();
        AppLog.i('window', '退出全屏，恢复窗口位置');
      }
    } catch (e) {
      AppLog.w('window', '切换全屏失败: $e');
    }
    return _fullscreen;
  }

  /// 启动恢复时发现上次是最大化：此时原生窗口还没被 Flutter 首帧 Show 出来，
  /// 立刻 ShowWindow(SW_MAXIMIZE) 会被随后的 Show(SW_SHOWNORMAL) 覆盖，
  /// 所以要等首帧显示之后再调用 [applyPendingMaximize]。
  static bool _pendingMaximize = false;

  /// 启动后前 3 秒不自动保存（此时窗口刚显示、最大化还在应用，避免把过渡状态写盘覆盖掉）。
  static DateTime? _saveNotBefore;

  static File _windowFile() {
    final base =
        Platform.environment['APPDATA'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    final sep = Platform.pathSeparator;
    return File('$base${sep}kekys${sep}window.json');
  }

  static int _findHwnd() {
    final api = _Win32.instance;
    if (api == null) return 0;
    final cls = _className.toNativeUtf16();
    try {
      return api.findWindowW(cls, nullptr);
    } finally {
      calloc.free(cls);
    }
  }

  /// 启动时调用：读取上次窗口位置并应用到当前窗口（会校验是否还在某个显示器工作区内）。
  static Future<void> restore() async {
    if (!Platform.isWindows) return;
    try {
      final f = _windowFile();
      if (!await f.exists()) {
        AppLog.i('window', '没有窗口记忆，使用默认尺寸');
        return;
      }
      final g = WindowGeometry.tryParse(jsonDecode(await f.readAsString()));
      if (g == null || !g.isSane) {
        AppLog.w('window', '窗口记忆文件无效，使用默认尺寸');
        return;
      }
      final api = _Win32.instance;
      final hwnd = _findHwnd();
      if (api == null || hwnd == 0) {
        AppLog.w('window', '未找到窗口句柄，跳过窗口位置恢复');
        return;
      }
      _hwnd = hwnd;

      // 以保存位置所在显示器的工作区为准；取不到就用默认值。
      var wl = 0, wt = 0, ww = 1920, wh = 1080;
      final rect = calloc<_RECT>();
      final mi = calloc<_MONITORINFO>();
      try {
        rect.ref.left = g.left;
        rect.ref.top = g.top;
        rect.ref.right = g.left + g.width;
        rect.ref.bottom = g.top + g.height;
        final hMon = api.monitorFromRect(rect, 2 /* MONITOR_DEFAULTTONEAREST */);
        if (hMon != 0) {
          mi.ref.cbSize = sizeOf<_MONITORINFO>();
          if (api.getMonitorInfoW(hMon, mi) != 0) {
            wl = mi.ref.workLeft;
            wt = mi.ref.workTop;
            ww = mi.ref.workRight - mi.ref.workLeft;
            wh = mi.ref.workBottom - mi.ref.workTop;
          }
        }
      } finally {
        calloc.free(rect);
        calloc.free(mi);
      }

      final fitted = g.clampedTo(
        workLeft: wl,
        workTop: wt,
        workWidth: ww,
        workHeight: wh,
      );
      api.setWindowPos(
        hwnd,
        0,
        fitted.left,
        fitted.top,
        fitted.width,
        fitted.height,
        0x0004 | 0x0010, // SWP_NOZORDER | SWP_NOACTIVATE
      );
      _pendingMaximize = fitted.maximized;
      _lastSaved = g;
      AppLog.i('window', '已恢复窗口位置: $fitted');
    } catch (e) {
      AppLog.w('window', '恢复窗口位置失败: $e');
    }
  }

  /// 在首帧显示之后调用：如果上次关闭时是最大化状态，等原生窗口 Show 出来后再最大化。
  ///
  /// 注意：原生端是在 Flutter 首帧渲染后才 `ShowWindow(SW_SHOWNORMAL)` 的，
  /// 必须用 IsWindowVisible 等到它真正可见之后再 `ShowWindow(SW_MAXIMIZE)`，
  /// 否则会被原生的 Show 覆盖回普通状态。
  static void applyPendingMaximize() {
    if (!Platform.isWindows || !_pendingMaximize) return;
    final api = _Win32.instance;
    if (api == null) return;
    if (_hwnd == 0) _hwnd = _findHwnd();
    if (_hwnd == 0) {
      _pendingMaximize = false;
      return;
    }
    var tries = 0;
    void attempt() {
      if (!_pendingMaximize) return;
      final h = _hwnd;
      if (h == 0) {
        _pendingMaximize = false;
        return;
      }
      if (api.isWindowVisible(h) == 0) {
        if (++tries > 80) {
          _pendingMaximize = false;
          AppLog.w('window', '等待窗口显示超时，取消恢复最大化');
          return;
        }
        Timer(const Duration(milliseconds: 100), attempt);
        return;
      }
      _pendingMaximize = false;
      api.showWindow(h, 3 /* SW_SHOWMAXIMIZED */);
      // 个别情况下原生 Show 刚结束还会把状态压回普通，250ms 后检查一次，必要时再最大化一次。
      Timer(const Duration(milliseconds: 250), () {
        if (Platform.isWindows && api.isZoomed(h) == 0) {
          api.showWindow(h, 3);
        }
      });
      AppLog.i('window', '已恢复最大化状态');
    }

    attempt();
  }

  /// 启动后调用：每 2 秒检查一次窗口位置，有变化就落盘（最多滞后 2 秒）。
  static void startAutoSave() {
    if (!Platform.isWindows || _readOnly) return;
    _saveNotBefore = DateTime.now().add(const Duration(seconds: 3));
    _timer ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => _captureAndSave(),
    );
  }

  /// 窗口尺寸/位置变化时（didChangeMetrics）防抖保存。
  static void scheduleSave() {
    if (!Platform.isWindows || _readOnly || _fullscreen) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _captureAndSave);
  }

  /// 退出前立即保存一次。
  static Future<void> saveNow() async {
    if (!Platform.isWindows || _readOnly || _fullscreen) return;
    _saveNotBefore = null;
    _debounce?.cancel();
    _captureAndSave();
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
    _debounce?.cancel();
    _debounce = null;
  }

  static void _captureAndSave() {
    try {
      if (_fullscreen) return;
      final notBefore = _saveNotBefore;
      if (notBefore != null && DateTime.now().isBefore(notBefore)) return;
      final api = _Win32.instance;
      if (api == null) return;
      if (_hwnd == 0) _hwnd = _findHwnd();
      final hwnd = _hwnd;
      if (hwnd == 0) return;
      if (api.isIconic(hwnd) != 0) return; // 最小化时不覆盖上次的位置

      final wp = calloc<_WINDOWPLACEMENT>();
      try {
        wp.ref.length = sizeOf<_WINDOWPLACEMENT>();
        if (api.getWindowPlacement(hwnd, wp) == 0) return;
        final showCmd = wp.ref.showCmd;
        if (showCmd == 2 /* SW_SHOWMINIMIZED */) return;
        final g = WindowGeometry(
          left: wp.ref.normalLeft,
          top: wp.ref.normalTop,
          width: wp.ref.normalRight - wp.ref.normalLeft,
          height: wp.ref.normalBottom - wp.ref.normalTop,
          maximized: showCmd == 3 /* SW_SHOWMAXIMIZED */,
        );
        if (!g.isSane) return;
        if (g == _lastSaved) return;
        _lastSaved = g;
        final f = _windowFile();
        if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
        f.writeAsStringSync(jsonEncode(g.toJson()), flush: true);
        AppLog.i('window', '窗口位置已保存: $g');
      } finally {
        calloc.free(wp);
      }
    } catch (e) {
      AppLog.w('window', '保存窗口位置失败: $e');
    }
  }
}

// ---------------------------------------------------------------------------
// Win32 结构体与函数（user32.dll）
// ---------------------------------------------------------------------------

final class _RECT extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

/// 与 Win32 MONITORINFO 布局一致（40 字节），字段摊平避免嵌套结构体。
final class _MONITORINFO extends Struct {
  @Uint32()
  external int cbSize;
  @Int32()
  external int monLeft;
  @Int32()
  external int monTop;
  @Int32()
  external int monRight;
  @Int32()
  external int monBottom;
  @Int32()
  external int workLeft;
  @Int32()
  external int workTop;
  @Int32()
  external int workRight;
  @Int32()
  external int workBottom;
  @Uint32()
  external int dwFlags;
}

/// 与 Win32 WINDOWPLACEMENT 布局一致（44 字节），字段摊平。
final class _WINDOWPLACEMENT extends Struct {
  @Uint32()
  external int length;
  @Uint32()
  external int flags;
  @Uint32()
  external int showCmd;
  @Int32()
  external int ptMinX;
  @Int32()
  external int ptMinY;
  @Int32()
  external int ptMaxX;
  @Int32()
  external int ptMaxY;
  @Int32()
  external int normalLeft;
  @Int32()
  external int normalTop;
  @Int32()
  external int normalRight;
  @Int32()
  external int normalBottom;
}

typedef _FindWindowWNative =
    IntPtr Function(Pointer<Utf16> lpClassName, Pointer<Utf16> lpWindowName);
typedef _FindWindowWDart =
    int Function(Pointer<Utf16> lpClassName, Pointer<Utf16> lpWindowName);
typedef _GetWindowPlacementNative =
    Int32 Function(IntPtr hWnd, Pointer<_WINDOWPLACEMENT> lpwndpl);
typedef _GetWindowPlacementDart =
    int Function(int hWnd, Pointer<_WINDOWPLACEMENT> lpwndpl);
typedef _SetWindowPosNative =
    Int32 Function(
      IntPtr hWnd,
      IntPtr hWndInsertAfter,
      Int32 x,
      Int32 y,
      Int32 cx,
      Int32 cy,
      Uint32 uFlags,
    );
typedef _SetWindowPosDart =
    int Function(int hWnd, int hWndInsertAfter, int x, int y, int cx, int cy,
        int uFlags);
typedef _ShowWindowNative = Int32 Function(IntPtr hWnd, Int32 nCmdShow);
typedef _ShowWindowDart = int Function(int hWnd, int nCmdShow);
typedef _IsIconicNative = Int32 Function(IntPtr hWnd);
typedef _IsIconicDart = int Function(int hWnd);
typedef _IsWindowVisibleNative = Int32 Function(IntPtr hWnd);
typedef _IsWindowVisibleDart = int Function(int hWnd);
typedef _IsZoomedNative = Int32 Function(IntPtr hWnd);
typedef _IsZoomedDart = int Function(int hWnd);
typedef _MonitorFromRectNative =
    IntPtr Function(Pointer<_RECT> lprc, Uint32 dwFlags);
typedef _MonitorFromRectDart = int Function(Pointer<_RECT> lprc, int dwFlags);
typedef _GetMonitorInfoWNative =
    Int32 Function(IntPtr hMonitor, Pointer<_MONITORINFO> lpmi);
typedef _GetMonitorInfoWDart =
    int Function(int hMonitor, Pointer<_MONITORINFO> lpmi);
typedef _MonitorFromWindowNative =
    IntPtr Function(IntPtr hwnd, Uint32 dwFlags);
typedef _MonitorFromWindowDart = int Function(int hwnd, int dwFlags);
typedef _GetWindowLongPtrWNative = IntPtr Function(IntPtr hWnd, Int32 nIndex);
typedef _GetWindowLongPtrWDart = int Function(int hWnd, int nIndex);
typedef _SetWindowLongPtrWNative =
    IntPtr Function(IntPtr hWnd, Int32 nIndex, IntPtr dwNewLong);
typedef _SetWindowLongPtrWDart =
    int Function(int hWnd, int nIndex, int dwNewLong);

class _Win32 {
  _Win32._(DynamicLibrary lib)
    : findWindowW = lib.lookupFunction<_FindWindowWNative, _FindWindowWDart>(
        'FindWindowW',
      ),
      getWindowPlacement = lib
          .lookupFunction<_GetWindowPlacementNative, _GetWindowPlacementDart>(
            'GetWindowPlacement',
          ),
      setWindowPos = lib
          .lookupFunction<_SetWindowPosNative, _SetWindowPosDart>(
            'SetWindowPos',
          ),
      showWindow = lib.lookupFunction<_ShowWindowNative, _ShowWindowDart>(
        'ShowWindow',
      ),
      isIconic = lib.lookupFunction<_IsIconicNative, _IsIconicDart>('IsIconic'),
      isWindowVisible = lib
          .lookupFunction<_IsWindowVisibleNative, _IsWindowVisibleDart>(
            'IsWindowVisible',
          ),
      isZoomed = lib.lookupFunction<_IsZoomedNative, _IsZoomedDart>('IsZoomed'),
      monitorFromRect = lib
          .lookupFunction<_MonitorFromRectNative, _MonitorFromRectDart>(
            'MonitorFromRect',
          ),
      getMonitorInfoW = lib
          .lookupFunction<_GetMonitorInfoWNative, _GetMonitorInfoWDart>(
            'GetMonitorInfoW',
          ),
      monitorFromWindow = lib
          .lookupFunction<_MonitorFromWindowNative, _MonitorFromWindowDart>(
            'MonitorFromWindow',
          ),
      // Windows x64 / arm64 下 LONG_PTR 为 64 位，统一用 GetWindowLongPtrW / SetWindowLongPtrW。
      getWindowLongPtr = lib
          .lookupFunction<_GetWindowLongPtrWNative, _GetWindowLongPtrWDart>(
            'GetWindowLongPtrW',
          ),
      setWindowLongPtr = lib
          .lookupFunction<_SetWindowLongPtrWNative, _SetWindowLongPtrWDart>(
            'SetWindowLongPtrW',
          );

  static _Win32? _instance;
  static bool _tried = false;

  static _Win32? get instance {
    if (!Platform.isWindows || _tried) return _instance;
    _tried = true;
    try {
      _instance = _Win32._(DynamicLibrary.open('user32.dll'));
    } catch (_) {
      _instance = null;
    }
    return _instance;
  }

  final int Function(Pointer<Utf16>, Pointer<Utf16>) findWindowW;
  final int Function(int, Pointer<_WINDOWPLACEMENT>) getWindowPlacement;
  final int Function(int, int, int, int, int, int, int) setWindowPos;
  final int Function(int, int) showWindow;
  final int Function(int) isIconic;
  final int Function(int) isWindowVisible;
  final int Function(int) isZoomed;
  final int Function(Pointer<_RECT>, int) monitorFromRect;
  final int Function(int, Pointer<_MONITORINFO>) getMonitorInfoW;
  final int Function(int, int) monitorFromWindow;
  final int Function(int, int) getWindowLongPtr;
  final int Function(int, int, int) setWindowLongPtr;
}