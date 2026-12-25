/// 应用元信息（与 pubspec.yaml 的 version 保持同步）。
const String kAppName = '可可影视';
const String kAppVersion = '1.2.0';
const String kAppBuild = '7';
const String kAppRepoUrl = 'https://github.com/IBUSHIVIP/TV-King';

/// 形如 `v1.2.0+7`，用于「设置与关于」窗口与日志。
String appVersionLabel() => 'v$kAppVersion+$kAppBuild';