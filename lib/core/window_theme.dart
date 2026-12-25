import 'dart:ffi';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:ffi/ffi.dart';

import 'app_log.dart';
import 'window_memory.dart';

/// 把应用当前主题同步到 Windows 原生标题栏（显示「TV King」那一行）。
///
/// - 深 / 浅模式：`DWMWA_USE_IMMERSIVE_DARK_MODE`（Win10 2004+ 用 20，旧版回退 19）
/// - Windows 11：额外用 `DWMWA_CAPTION_COLOR` / `DWMWA_TEXT_COLOR` / `DWMWA_BORDER_COLOR`
///   把标题栏底色、文字色、边框色精确对齐应用色板；旧系统不支持时自动退化为仅深浅模式。
/// 非 Windows 平台为空操作（Android 由状态栏 / 导航栏样式负责）。
class WindowTheme {
  WindowTheme._();

  static int _lastKey = -1;
  static int _lastDark = 0;
  static int _lastBg = 0;
  static int _lastText = 0;
  static int _lastBorder = 0;
  static bool _loggedCustomColor = false;

  /// 强制下次 [apply] 真正下发（系统亮度变化 / 退出全屏后原生标题栏可能被重置）。
  static void invalidate() {
    _lastKey = -1;
  }

  /// 用上次的主题参数重新下发一次（退出全屏、窗口重建等场景）。
  static void reapply() {
    if (!Platform.isWindows || _lastKey == -1) return;
    _push(WindowMemory.currentWindowHandle(), _lastDark, _lastBg, _lastText, _lastBorder);
  }

  /// 应用主题色板；参数不变时不会重复调用 DWM。
  static void apply({
    required bool dark,
    required Color background,
    required Color text,
    required Color border,
  }) {
    if (!Platform.isWindows) return;
    final bg = _colorRef(background);
    final fg = _colorRef(text);
    final bd = _colorRef(border);
    final key = Object.hash(dark, bg, fg, bd);
    if (key == _lastKey) return;
    final hwnd = WindowMemory.currentWindowHandle();
    if (hwnd == 0) return; // 窗口还没创建好，下次重建再试
    _lastKey = key;
    _lastDark = dark ? 1 : 0;
    _lastBg = bg;
    _lastText = fg;
    _lastBorder = bd;
    _push(hwnd, _lastDark, bg, fg, bd);
  }

  static int _colorRef(Color c) {
    final r = (c.r * 255).round().clamp(0, 255);
    final g = (c.g * 255).round().clamp(0, 255);
    final b = (c.b * 255).round().clamp(0, 255);
    return r | (g << 8) | (b << 16); // COLORREF = 0x00BBGGRR
  }

  static void _push(int hwnd, int dark, int bg, int text, int border) {
    final api = _Dwm.instance;
    if (api == null || hwnd == 0) return;
    final p = calloc<Uint32>();
    try {
      // 1) 深 / 浅模式（新属性 20；Win10 1909/2004 早期用 19）
      p.value = dark;
      final hrDark = api.setAttribute(hwnd, 20, p.cast<Void>(), 4);
      if (hrDark < 0) {
        api.setAttribute(hwnd, 19, p.cast<Void>(), 4);
      }
      // 2) Windows 11 自定义标题栏底色 / 文字色 / 边框色；旧系统返回错误码，忽略即可
      p.value = bg;
      final hrCaption = api.setAttribute(hwnd, 35, p.cast<Void>(), 4);
      p.value = text;
      api.setAttribute(hwnd, 36, p.cast<Void>(), 4);
      p.value = border;
      api.setAttribute(hwnd, 34, p.cast<Void>(), 4);
      if (!_loggedCustomColor) {
        _loggedCustomColor = true;
        AppLog.i(
          'window',
          hrCaption >= 0
              ? '标题栏主题已同步: ${dark == 1 ? '深色' : '浅色'}（自定义底色）'
              : '标题栏主题已同步: ${dark == 1 ? '深色' : '浅色'}（系统底色）',
        );
      }
    } catch (e) {
      AppLog.w('window', '同步标题栏主题失败: $e');
    } finally {
      calloc.free(p);
    }
  }
}

typedef _DwmSetWindowAttributeNative =
    Int32 Function(IntPtr hwnd, Uint32 attribute, Pointer<Void> value, Uint32 size);
typedef _DwmSetWindowAttributeDart =
    int Function(int hwnd, int attribute, Pointer<Void> value, int size);

class _Dwm {
  _Dwm._(DynamicLibrary lib)
    : setAttribute = lib
          .lookupFunction<_DwmSetWindowAttributeNative, _DwmSetWindowAttributeDart>(
            'DwmSetWindowAttribute',
          );

  static _Dwm? _instance;
  static bool _tried = false;

  static _Dwm? get instance {
    if (!Platform.isWindows || _tried) return _instance;
    _tried = true;
    try {
      _instance = _Dwm._(DynamicLibrary.open('dwmapi.dll'));
    } catch (_) {
      _instance = null;
    }
    return _instance;
  }

  final int Function(int, int, Pointer<Void>, int) setAttribute;
}