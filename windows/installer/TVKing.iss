; ============================================================================
; TV King Windows 安装包（Inno Setup 6）
;
; 设计要点（I13）：
;   - 默认安装到当前用户的 %LOCALAPPDATA%\Programs\TVKing，安装向导可改到任意可写路径；
;     采用最低权限（PrivilegesRequired=lowest），不需要管理员身份，也保证应用内静默升级
;     不会触发 UAC 弹窗。
;   - 安装时可选「开机自动启动」（写入 HKCU Run）与「创建桌面快捷方式」；再次覆盖升级时
;     通过 UsePreviousTasks=yes 保留用户之前的选择。
;   - 运行数据（state.json / window.json / logs / updates）由程序统一写在
;     「安装目录\TVKingData」；安装包文件列表不包含 TVKingData，升级/卸载不会覆盖或删除用户数据。
;     不使用 `data` 作为用户数据目录：Flutter Windows 运行时自身的 `data\` 存放 app.so / flutter_assets。
;   - 应用内升级会执行：
;       TVKing-Setup-v<版本>.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
;         /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS /DIR="<当前安装目录>"
;     安装结束后由 [Run] 的 postinstall 项自动启动新版 kekys.exe。
;
; 编译（仅在 GitHub Actions 上执行，本地不打包）：
;   ISCC.exe /DAppVersion=1.5.3 windows\installer\TVKing.iss
; 输出：dist\TVKing-Setup-v1.5.3.exe
; ============================================================================

#ifndef AppVersion
  #define AppVersion "1.5.3"
#endif

#define AppName "TV King"
#define AppExeName "kekys.exe"
#define AppPublisher "TV King"
#define AppRepoUrl "https://github.com/IBUSHIVIP/TV-King"

[Setup]
; AppId 固定不变：覆盖安装 / 应用内升级靠它识别同一个软件，请勿修改。
AppId={{8F3C2A71-5D4E-4B9A-A6C1-7E2D9F4B8C30}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppCopyright=Copyright (C) 2026 {#AppPublisher}. For personal use only.
AppSupportURL={#AppRepoUrl}/releases
AppUpdatesURL={#AppRepoUrl}/releases
VersionInfoVersion={#AppVersion}.0
VersionInfoProductVersion={#AppVersion}.0
VersionInfoTextVersion={#AppVersion}
VersionInfoProductTextVersion={#AppVersion}
VersionInfoProductName={#AppName}
VersionInfoCompany={#AppPublisher}
VersionInfoDescription={#AppName} 安装程序

; 默认安装到当前用户目录，可在向导「选择目标位置」页改成任意可写目录（如 D:\TV King）。
DefaultDirName={localappdata}\Programs\TVKing
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=no
PrivilegesRequired=lowest
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
MinVersion=10.0

; 单文件安装包：TVKing-Setup-v<版本>.exe
OutputDir=..\..\dist
OutputBaseFilename=TVKing-Setup-v{#AppVersion}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no

; 升级行为：保留上次勾选的任务（桌面快捷方式 / 开机自启动）；
; 安装前由 Restart Manager 请求关闭占用文件的程序，静默升级时允许强制关闭。
UsePreviousTasks=yes
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "chinesesimplified"; MessagesFile: "ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加任务："; Flags: checkedonce
Name: "autostart"; Description: "登录 Windows 后自动启动 TV King"; GroupDescription: "启动选项："; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Dirs]
; 运行数据目录：程序把收藏 / 历史 / 设置 / 窗口位置 / 日志 / 更新包全部写在这里。
; 独立于 Flutter 运行时的 `data\` 目录；不加入 [Files]，所以升级覆盖不会动它；
; 卸载时里面有用户数据也会保留。
Name: "{app}\TVKingData"

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Comment: "{#AppName} 影视客户端"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Comment: "{#AppName} 影视客户端"; Tasks: desktopicon

[Registry]
; 开机自启动：仅当前用户（HKCU），卸载时自动清理该值。
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "{#AppName}"; ValueData: """{app}\{#AppExeName}"""; Flags: uninsdeletevalue; Tasks: autostart

[Run]
; 交互安装时显示在完成页；静默升级（/VERYSILENT）时安装结束后自动启动新版。
Filename: "{app}\{#AppExeName}"; Description: "立即启动 {#AppName}"; WorkingDir: "{app}"; Flags: nowait postinstall