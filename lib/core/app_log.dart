import 'dart:io';

/// 轻量日志：写入 `%APPDATA%\kekys\logs\app.log`。
///
/// - 单文件超过 [defaultMaxBytes]（1 MB）时轮转：app.log → app.1.log → app.2.log，最多保留 3 份；
/// - 所有写入都吞掉异常，日志失败绝不影响主流程；
/// - 启动时调用一次 [init]，之后任意位置直接 `AppLog.i/w/e(tag, msg)`。
class AppLog {
  AppLog._();

  static const int defaultMaxBytes = 1024 * 1024;
  static const int maxFiles = 3;

  static File? _file;
  static String _dirPath = '';
  static int _maxBytes = defaultMaxBytes;

  /// 日志目录（未初始化时为空串）。
  static String get dirPath => _dirPath;

  /// 日志文件完整路径（未初始化时为空串）。
  static String get filePath => _file?.path ?? '';

  static String defaultLogDir() {
    final base =
        Platform.environment['APPDATA'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    return '$base${Platform.pathSeparator}kekys${Platform.pathSeparator}logs';
  }

  /// [dir] / [maxBytes] 仅用于测试注入。
  static void init({String? dir, int maxBytes = defaultMaxBytes}) {
    try {
      _maxBytes = maxBytes;
      _dirPath = dir ?? defaultLogDir();
      final d = Directory(_dirPath);
      if (!d.existsSync()) d.createSync(recursive: true);
      final f = File('$_dirPath${Platform.pathSeparator}app.log');
      if (f.existsSync() && f.lengthSync() > _maxBytes) {
        _rotate(_dirPath, f);
      }
      _file = f;
    } catch (_) {
      _file = null;
    }
  }

  static void i(String tag, String message) => _write('INFO', tag, message);

  static void w(String tag, String message) => _write('WARN', tag, message);

  static void e(String tag, String message, [Object? error, StackTrace? stack]) {
    final extra = error == null ? '' : ' | $error';
    _write('ERROR', tag, '$message$extra');
    if (stack != null) {
      final first = stack.toString().split('\n').take(6).join(' <- ');
      _write('ERROR', tag, '  $first');
    }
  }

  static void _rotate(String dir, File current) {
    final sep = Platform.pathSeparator;
    try {
      final oldest = File('$dir${sep}app.${maxFiles - 1}.log');
      if (oldest.existsSync()) oldest.deleteSync();
      for (var i = maxFiles - 2; i >= 1; i--) {
        final f = File('$dir${sep}app.$i.log');
        if (f.existsSync()) f.renameSync('$dir${sep}app.${i + 1}.log');
      }
      current.renameSync('$dir${sep}app.1.log');
    } catch (_) {
      // 轮转失败就直接继续往当前文件追加。
    }
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static void _write(String level, String tag, String message) {
    final f = _file;
    if (f == null) return;
    try {
      if (f.existsSync() && f.lengthSync() > _maxBytes) {
        _rotate(_dirPath, f);
      }
      final now = DateTime.now();
      final ts =
          '${now.year}-${_two(now.month)}-${_two(now.day)} '
          '${_two(now.hour)}:${_two(now.minute)}:${_two(now.second)}.'
          '${now.millisecond.toString().padLeft(3, '0')}';
      final oneLine = message.replaceAll('\r', ' ').replaceAll('\n', ' ⏎ ');
      f.writeAsStringSync(
        '$ts [$level] [$tag] $oneLine\n',
        mode: FileMode.append,
        flush: false,
      );
    } catch (_) {
      // 忽略写日志失败。
    }
  }
}