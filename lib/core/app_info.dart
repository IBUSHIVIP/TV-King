/// 应用元信息（与 pubspec.yaml 的 version 保持同步）。
const String kAppName = '可可影视';
const String kAppVersion = '1.0.0';
const String kAppBuild = '5';
const String kAppRepoUrl = 'https://github.com/IBUSHIVIP/TV-King';

/// 形如 `v1.0.0+5`，用于「关于」窗口与日志。
String appVersionLabel() => 'v$kAppVersion+$kAppBuild';