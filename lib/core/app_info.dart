/// 应用元信息（与 pubspec.yaml 的 version 保持同步）。
const String kAppName = 'TV King';
const String kAppVersion = '1.5.0';
const String kAppBuild = '10';
const String kAppRepoUrl = 'https://github.com/IBUSHIVIP/TV-King';

/// 形如 `v1.4.0+9`，用于「设置与关于」窗口与日志。
String appVersionLabel() => 'v$kAppVersion+$kAppBuild';