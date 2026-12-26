# TV King（Flutter 双端客户端 · 个人自用）

Flutter 单代码库，当前进度：**I13 完成**（Windows 本地安装版 + Android，同一套代码；两个平台的发布包均由 GitHub Actions 构建，本地不打包；Windows 安装包 `TVKing-Setup-v*.exe` 可指定安装路径、可选开机自动启动，软件内更新会下载安装包并静默覆盖原安装目录后自动重启；运行数据（收藏 / 历史 / 设置 / 窗口位置 / 日志 / 更新包）全部存放在「安装目录\TVKingData」；继续保留代理自动识别、顶部播放控制栏、圆角矩形 UI、主题切换（含标题栏）等此前全部功能）。

## 已有功能（I1）

- 首页 5 个频道：电影 / 电视剧 / 动漫 / 综艺 / 短剧（每频道首屏 48–64 部）
- 搜索：自动取首页隐藏令牌 `t` → `/search?k=&t=`，结果海报 + 年份/地区/类型/演员
- 详情：海报、标签、导演/演员、简介、播放线路（按顺序对应选集）
- 播放：解析播放页内嵌的 `src: "https://.../index.m3u8"`，`media_kit`（libmpv）播放 HLS
- 失败提示：空地址（APP 专属线路）给出「返回换线路」；15 秒没画面提示线路可能失效

## I2 新增

- 自动选线：详情页按线路记忆排序，逐条探测首集，第一条可播的自动选中
- 自动换线：播放页解析失败或 15 秒起播超时 → 自动切下一条未试线路
- 线路记忆：每条线路的成功/失败记录落盘，下次打开优先选能播的
- 连续播放：播完自动下一集；顶栏「下一集」「换线路 / 选集」面板
- 倍速：0.75x / 1.0x / 1.25x / 1.5x / 2.0x 循环，记忆上次选择
- 音量：顶栏静音按钮 + 音量滑块，记忆上次音量
- 断点续播：详情页显示「上次看到：线路 · 集 · 时间」+「继续观看」；起播后自动跳到上次位置，可点「从头播放」
- 本地状态文件：`%APPDATA%\kekys\state.json`（删掉即重置全部记忆）

## I3 新增

- 影视库筛选页：首页顶栏「筛选」→ 当前频道的 `/show` 页，5 组条件（类型/地区/语言/年份/排序）点选即切，底部「上一页 / 下一页」翻页
- 搜索历史：自动记录、去重置顶、最多 12 条，首页搜索框下方显示 chips（点击重搜 / × 删除 / 清空）
- 骨架屏：首页加载时显示脉冲占位卡
- 播放页键盘快捷键：空格 播放/暂停、←/→ ±10 秒、↑/↓ 音量 ±5、M 静音、N 下一集

## I4 新增

- 我的片库：首页顶栏「收藏」「历史」入口 → 片库页，顶部 Tab「收藏 / 观看历史」
  - 收藏：详情页顶栏「收藏 / 已收藏」按钮；片库网格显示，右上角 × 取消收藏
  - 观看历史：按最近观看倒序，最多 100 条；显示线路/集数/进度/上次观看时间；「继续观看」一键续播；可删单条、可「清空历史」（二次确认）
- 线路成功率：每条线路统计累计成功/失败与成功率（「成功率 67%」），排序同档内按成功率降序；详情页线路 chip 悬停显示「线路「X」成功 a 次 · 失败 b 次 · 成功率 p%」
- 修复：进入播放页时新播放器默认音量/倍速会把上次保存的设置冲掉（现在流监听只同步 UI，只在用户操作时写入设置）
- 本地状态 `%APPDATA%\kekys\state.json` 现包含 `sources / history / favorites / searchHistory / settings`

## I5 新增

- 仓库与自动化发布：`https://github.com/IBUSHIVIP/TV-King`
  - `.github/workflows/ci.yml`：push main / PR 自动跑 `flutter analyze` + `flutter test`
  - `.github/workflows/windows-release.yml`：推送 `v*` 标签（或手动触发）→ 测试 → `flutter build windows --release` → 打包 `kekys-win-x64-v<版本>.zip` → 上传 artifact → 自动创建 GitHub Release 并附 zip
  - **本地不再打包**，发布包只在 GitHub Actions 生成；本地只保留源码与测试
- 图标与版本：新应用图标（`windows/runner/resources/app_icon.ico`，16–256 多尺寸）；`pubspec.yaml` 版本 `1.0.0+5`；exe 属性：可可影视 / 可可影视 PC 客户端 / TV-King
- 窗口位置记忆（`lib/core/window_memory.dart`，纯 dart:ffi 调 user32.dll，无第三方插件）：`%APPDATA%\kekys\window.json` 记录位置 / 尺寸 / 是否最大化；启动恢复时按所在显示器工作区夹回；最大化等原生窗口显示后再应用
- 出口 IP 自检（`lib/core/network_check.dart`）：启动时直连 `myip.ipip.net` 检查出口 IP；非中国大陆（含港澳台）时首页顶部红色警示并带「重新检测」按钮；检测服务不可达时灰色提示
- 运行日志（`lib/core/app_log.dart`）：`%APPDATA%\kekys\logs\app.log`，1 MB 轮转保留 3 份；记录启动、HTTP 请求、自动选线、播放/换线、异常等
- 首页顶栏新增「关于」：版本、出口 IP、数据目录、日志文件、仓库地址，可一键打开数据 / 日志目录

## I6 新增（Android 端 + apple-design 界面重构）

- **Android 端**（`android/`，`applicationId com.tvking.kekys`，应用名「可可影视」，版本 `1.1.0+6`）
  - 与 Windows 共用全部业务代码；`lib/core/app_paths.dart` 解析平台数据目录（Windows `%APPDATA%\kekys`；Android 为应用私有目录 `getApplicationSupportDirectory()`）
  - 播放内核仍为 media_kit，Android 使用 `media_kit_libs_android_video`（ExoPlayer 后端），桌面播放逻辑不变
  - `AndroidManifest.xml`：联网权限、`usesCleartextTraffic`（兼容 http 流）、`enableOnBackInvokedCallback`
  - 图标：由桌面 `app_icon.png` 生成全部 mipmap 图标的传统图标 + Android 8+ 自适应图标（前景透明、背景 `#1C2131`）；深色冷启动画面（`launch_background` 深色底 + 图标，Android 12+ 启动画面同样深色，不闪白）
  - 发布签名：`android/app/build.gradle.kts` 读取 `android/key.properties`（GitHub Actions 构建时由 Secrets 生成）；本地无该文件时自动退回 debug 签名
  - **只在 GitHub Actions 打 Android 包**：`windows-release.yml` 新增 `build-android` job（ubuntu-latest + Java 17 + Flutter 3.50.4），产出 `kekys-android-v<版本>.apk` 并追加到同一个 GitHub Release
- **界面按 Apple HIG 重构**（技能 `apple-design`，主张「暖琥珀放映厅」）
  - 深浅两套语义色板（`lib/ui/theme.dart`，`ThemeMode.system` 跟随系统，不提供应用内开关）：深色像熄灯放映厅，浅色像白纸节目单；琥珀色只给主操作 / 选中 / 进度
  - 全站文字对比度经单测锁定 ≥ 4.5:1；浅色下用深琥珀 `accentInk` 做文字 / 图标，`accent` 填充与底色 ≥ 3:1
  - 字号层级：手机正文 15–16、最小 12；桌面 13.5、最小 11.5；避免 Light 字重
  - 响应式：宽度 < 700 为紧凑版式——首页两行顶栏、详情页竖向头部（112×168 海报）、片库/筛选/播放页均有手机布局；桌面保持原有高密度布局；网格按 600 / 960 宽度分档
  - 触控目标：手机 ≥ 44dp，桌面按钮 ≥ 34、文字/图标按钮 ≥ 28–32
  - 选中态不只靠颜色：琥珀填充 + ✓ 图标 + `Semantics(selected)`；所有按钮/卡片补语义标签
  - 尊重「减弱动效」：骨架屏在系统关闭动画时不再闪烁；播放页固定深色影厅色板并适配安全区
  - 单测新增 `test/theme_test.dart` 11 条（对比度、主题扩展、控件高度、网格分档），`flutter test` 共 35 条全过

## I7 新增（应用内升级 + 主题切换；Windows 仅免安装版）

- 版本 `1.2.0+7`；Windows 端**只提供免安装便携版**（zip 解压即用，无安装程序）
- **应用内升级**（`lib/core/updater.dart` + `lib/ui/settings_dialog.dart`）
  - 启动 3 秒后静默检查 GitHub 最新 Release（`/releases/latest`）；有新版本时设置齿轮图标亮起琥珀小圆点，并弹一条 8 秒提示条「发现新版本 vX.Y.Z · 查看更新」
  - 「设置与关于」里提供「检查更新」「下载并升级 / 下载并安装」：显示更新说明、安装包名与大小、实时下载进度（MB / 百分比）
  - **Windows 免安装版原位升级**：下载 `kekys-win-x64-v*.zip` → Windows 自带 `tar.exe` 解压校验（必须含 `kekys.exe`）→ 预检查安装目录可写 → 生成隐藏 PowerShell 脚本 → 当前进程退出 → 脚本等待进程结束后覆盖程序文件并自动重启 `kekys.exe`；用户数据在 `%APPDATA%\kekys` 不受影响；更新完的新进程启动时自动清理 `updates` 残留
  - **Android 应用内升级**：下载 `kekys-android-v*.apk` 到应用缓存 `updates/` → MethodChannel（`kekys/updater`）调用 `FileProvider` 生成 `content://` URI → 调起系统安装器（`ACTION_VIEW` + `application/vnd.android.package-archive`）；未授权「安装未知应用」时自动跳到系统授权页并提示返回重试；同签名可直接覆盖升级并保留数据
  - 网络策略：更新检查/下载走独立 `HttpOverrides` 通道，不受站点直连限制；Windows 自动读取系统代理（注册表 `ProxyEnable` / `ProxyServer`，兼容 Clash 等），有代理时优先代理、失败回退直连；站点业务请求最初强制 `DIRECT`（I10 起改为智能直连 + 系统代理自动回退，见 I10 章节）
- **应用内主题切换**
  - `LocalStore` 新增 `themeMode`（`system` / `light` / `dark`，默认 `system`），持久化到 `state.json`，变化时 `notifyListeners()`；`KekysApp` 监听后立即整站切换并记住选择
  - 首页顶栏「关于」入口升级为「设置与关于」（齿轮 `Icons.settings_outlined`），外观主题三选一：跟随系统 / 浅色 / 深色（选中态琥珀底 + ✓ + `Semantics(selected)`）
  - 播放页仍固定深色影厅色板（覆盖在视频上的控制层不随主题变化）
- 单测新增 `test/i7_core_test.dart` 9 条（版本号比较、Release 解析选包、大小格式化、主题设置持久化与旧数据兼容），`flutter test` 共 43 条全过

## I8 新增（播放控制栏 + 圆角矩形 UI + TV King 品牌 + 标题栏主题）

- 版本 `1.3.0+8`，软件更名为 **TV King**（窗口标题、exe 属性、Android 应用名、首页 / 设置页品牌区同步；内部可执行文件名与发布资产名保持 `kekys*` 不变，保证旧版应用内升级兼容）
- **新图标**：用户提供的 SVG（`assets/branding/tv_king_icon.svg`）渲染生成 Windows `app_icon.ico`（16–256 九尺寸）与 Android mipmap / 自适应图标，并作为应用内品牌图标（`assets/branding/tv_king_icon.png`）
- **播放控制栏**（`lib/ui/widgets/player_controls.dart` + `player_page.dart`）固定在视频区域正上方居中：
  - 宽屏两行：播放/暂停、快退/快进 10 秒、时间、进度条、全屏；音量滑块/静音、倍速、下一集、线路/选集
  - 窄屏（手机 / 小窗）自动折成三行，按钮 ≥ 44dp，全部带 tooltip / 语义标签
  - 播放中 3 秒无操作自动淡出；暂停、鼠标悬停控制栏、拖动进度条时保持显示；点击画面显示/隐藏
  - 全屏：Windows 无边框铺满当前显示器，Esc / F / F11 或双击画面切换，退出恢复原位置与最大化状态；Android 沉浸式横屏全屏；全屏期间不写 `window.json`
- **圆角矩形 UI**：卡片 16 / 控件 12 / 浮层 20 / 底部面板 24；全局 Slider 圆角轨道、SnackBar / Dialog / Tooltip / 滚动条同步圆角，海报、标签、骨架屏、收藏取消按钮等统一圆角矩形
- **主题覆盖窗口外框**（`lib/core/window_theme.dart`）：Windows 标题栏（显示「TV King」那一行）随浅色/深色主题实时切换深浅模式、底色、文字色与边框色（Win11 自定义配色，旧系统自动退化为系统深浅底色）；Android 状态栏/导航栏同步主题
- 单测新增 `test/player_controls_test.dart` 4 条（圆角刻度、宽屏回调齐全、320 宽窄屏不溢出、末集/全屏/无时长态），`flutter test` 共 48 条全过

## I9 新增（Windows 免安装版改为单文件 exe）

- 版本 `1.4.0+9`；Windows 发布资产只有一个 `TVKing-win-x64-v1.4.0.exe`（不再发布 zip / 文件夹），外层 exe 带 TV King 新图标与文件属性（TV King / 1.4.0）
- **单文件启动器**（`windows/launcher/TVKingLauncher.cs`，C# 5，CI 用 Windows 自带 `csc.exe` 编译）
  - 构建时把 Flutter Release 目录压成 `app.zip`，与 `version.txt` 作为资源嵌入启动器
  - 首次运行 / 版本变化：解压到 `%LOCALAPPDATA%\TVKing\versions\<版本>\`（先写临时目录再原子改名）→ 启动 `kekys.exe`；同版本再次运行直接跳过解压（约 0.1–0.3 秒）
  - 启动成功后清理旧版本目录；旧版本仍在运行时自动跳过；可用 `TVKING_LAUNCHER_HOME` 覆盖释放目录（测试/绿色部署）
  - 用户数据仍在 `%APPDATA%\kekys`（收藏 / 历史 / 设置 / 窗口位置 / 日志），升级不丢
- **应用内升级适配单文件 exe**（`lib/core/updater.dart` + `lib/ui/settings_dialog.dart`）
  - 更新检查识别 `TVKing-win-x64-v*.exe`（Android 仍为 `kekys-android-v*.apk`）
  - 下载到 `%APPDATA%\kekys\updates\<资产名>` → 校验体积 ≥1 MB 且以 `MZ` 开头 → 启动新版 exe 并传 `--update --wait-pid <当前PID>` → 当前进程退出
  - 新版启动器等旧进程退出（≤30 秒）→ 解压新版本 → 启动新 `kekys.exe` → 清理旧版本目录；不再需要 PowerShell 替换脚本
  - **兼容说明**：v1.3.0 及更早版本的更新器只识别旧 `kekys-win-x64-v*.zip`，升级到 v1.4.0 需手动下载一次单文件 exe；从 v1.4.0 起恢复应用内一键升级
- 单测更新 `test/i7_core_test.dart`（Windows 只挑单文件 exe、忽略旧 zip、PE 文件校验、升级参数），`flutter test` 共 50 条全过
- CI / Release 工作流：Windows job 新增单文件打包步骤（压 payload → 生成版本信息 → csc 编译 → 删除中间文件），artifact 与 Release 资产为单个 exe

## I10 新增（代理兼容网络层 + 网络诊断）

- 版本 `1.5.0+10`；**开启系统代理（如 SakuraCat / Clash 系统代理）时软件仍可正常加载与播放**，不再强制要求关闭代理
- **站点线路模式**（`lib/core/network_route.dart` + `lib/core/site_client.dart`，设置页「网络与代理」三选一，持久化到 `state.json` 的 `settings.siteRouteMode`）
  - `智能`（默认）：优先直连（不读系统代理）；直连连接层失败且检测到 Windows 系统代理时，自动改走系统代理；自动回退成功后再 5 分钟内优先走代理，避免反复等超时；站点返回 HTTP 响应（如 503）则不再换线路重试
  - `始终直连`：只走直连，不读系统代理
  - `系统代理优先`：先走系统代理，失败回退直连；未检测到系统代理时直接走直连
  - 代理串规范化兼容 `http://host:port`、`host:port`、`http=...;https=...` 与 `user:pass@host:port`
- **海报与播放器跟随同一出口**（`lib/main.dart` + `lib/ui/player_page.dart`）
  - `_AppHttpOverrides.findProxy` 统一按 `SiteNetwork.findProxyFor` 返回直连或当前系统代理，`Image.network` 海报自动跟随
  - 每次 `player.open` 前对 libmpv 设置 `http-proxy` 属性（直连时置空、走代理时填系统代理地址），HLS 拉流跟随站点线路
- **准确区分故障原因**（`lib/core/site_client.dart`）
  - 站点可连通但返回 5xx：提示「站点服务器暂时不可用（HTTP 5xx），与本地网络或代理无关，请稍后重试」，不再误报为代理问题
  - 直连与系统代理都连不上：提示检查网络并运行「网络诊断」；只走直连失败：提示当前未使用代理、可在设置切换模式
  - 连接超时 7 秒、整请求超时 12 秒；`SiteClient.close()` 释放连接池
- **网络诊断**（`lib/core/network_diagnostics.dart` + `lib/ui/network_diagnostics_dialog.dart`）
  - 从设置页「网络与代理 → 网络诊断」或首页错误页「网络诊断」打开；自动运行并显示结论卡 + 四项明细（系统代理、直连出口 IP、系统代理出口 IP、站点·直连、站点·系统代理）
  - 结论覆盖：直连 200 正常 / 仅系统代理 200（智能模式会自动切换）/ 站点 5xx 故障与代理无关 / 401·403 拒绝访问 / 出口 IP 在境外（提示 TUN 全局与直连规则）/ 站点或线路故障
  - `checkEgressIp` 支持指定代理；`updater.dart` 复用 `SystemProxyDetector`（5 秒缓存，可强制刷新）
- **设置页「网络与代理」区块**：三枚线路模式 chip（带语义标签与选中态）、实时系统代理状态、「网络诊断」入口；关闭设置后若线路模式改变自动重检出口 IP 并刷新当前内容
- 单测新增 `test/i10_network_test.dart` 16 条（代理串规范化、模式解析与持久化、尝试顺序、本地假代理/假站点：直连成功不碰代理、直连失败自动回退、强制直连不回退、503 不换线路、代理优先失败回退直连、失败文案、6 种诊断结论）；`flutter analyze` 无问题，`flutter test` 共 66 条全过
- **已知限制**：站点只对国内 IP 开放。若代理客户端开启的是 **TUN / 全局模式**（无系统代理端口或代理出口为境外 IP），系统层会接管所有流量，软件无法绕过；此时请在代理客户端把 `103.51.147.112` 及播放域名设为直连规则，或改用非全局的系统代理模式。运行「网络诊断」可看到直连出口与代理出口的实际 IP

## I11 新增（软件内更新同步替换桌面入口 exe）

- 版本 `1.5.1+11`；修复「软件内更新后桌面 exe 仍是旧版、双击桌面旧 exe 会把运行版本拉回旧版并清理新版目录」的问题
- **入口路径传递**：单文件启动器启动内层 `kekys.exe` 时通过环境变量 `TVKING_LAUNCHER_EXE` 传入用户实际双击的入口 exe 完整路径（桌面 / 任意目录 / 自定义文件名均可）
- **软件内更新同步入口 exe**（`lib/core/updater.dart`）
  - `applyWindowsUpdate` 下载并校验新版单文件 exe 后，若入口路径已知且存在，调用 `syncPortableLauncherFile` 把新版 exe 复制到入口所在目录并原子替换：
    - 默认版本命名 `TVKing-win-x64-v*.exe` → 改名替换为新资产名（如 `TVKing-win-x64-v1.4.0.exe` → `TVKing-win-x64-v1.5.1.exe`），旧文件删除
    - 自定义文件名（如 `我的电视.exe`）→ 保留原名，只把内容更新为新版
    - 替换前先写临时文件并校验 PE 头与体积；失败自动回滚原文件，并退回从更新目录启动（不影响升级本身）
  - 更新完成后启动桌面上的新版 exe（带 `--update --wait-pid`），后续启动与更新都以桌面新版为入口
- **兼容旧版直接升级**（`windows/launcher/TVKingLauncher.cs`）
  - v1.4.0 / v1.5.0 的旧更新器从 `%APPDATA%\kekys\updates\` 拉起新版 exe 时，新启动器检测到自己位于 updates 目录且带 `--update`，会在系统桌面查找旧版 `TVKing-win-x64-v*.exe`（用 `ProductName=TV King` 与文件版本双重校验）：
    - 只有一个旧版候选时直接替换为当前版本；多个旧版时按旧进程版本目录（`versions\<版本>\kekys.exe`）精确匹配唯一文件，匹配不到则跳过不误删
    - 同步成功后把桌面新 exe 路径传给内层应用；同步失败/桌面无旧版则把临时 updates 路径置空，不影响启动
  - 支持 `TVKING_SYNC_DESKTOP_DIR` 环境变量覆盖桌面目录（仅测试 / 绿色部署用）
  - 启动器日志写入 `%LOCALAPPDATA%\TVKing\launcher.log`（同步结果与传入入口路径）
- 单测新增 `test/i11_launcher_sync_test.dart` 8 条（默认命名改为新资产名、自定义名保留、默认文件替换、已存在目标覆盖、无效下载回滚、入口不存在、重复同步幂等）；`flutter analyze` 无问题，`flutter test` 共 74 条全过
- 本地临时冒烟：用 csc 编译模拟 v1.4.0 桌面启动器与 v1.5.1 updates 启动器，验证 `--update` 时桌面旧 v1.4.0 被替换为 v1.5.1、旧文件删除、解压目录就绪、日志记录同步路径；另验证从桌面启动时内层应用收到正确的 `TVKING_LAUNCHER_EXE`
- **升级说明**：v1.4.0/v1.5.0 用户本次点「下载并升级」后，只要旧 exe 仍以默认文件名放在桌面，桌面文件会自动变为 `TVKing-win-x64-v1.5.1.exe`；若旧 exe 改过名或放在其它目录，本次升级后请手动用新版 exe 替换一次（数据不受影响），从 v1.5.1 起后续更新都会自动同步原位置

## I12 新增（代理自动识别：系统代理 + 本机代理客户端；原站直连优先）

- 版本 `1.5.2+12`；解决「代理软件在运行，但网络诊断显示未检测到系统代理（仅直连）」的问题，软件现在自动识别两种代理形态：
  1. Windows 系统代理（`ProxyEnable=1` 且 `ProxyServer` 可解析，沿用 I10）
  2. **本机代理客户端**：系统代理开关未开启时，自动扫描正在运行的 SakuraCat / Clash / mihomo / v2rayN / Xray / sing-box / FlClash / NekoRay 等客户端进程的回环监听端口，并实际验证该端口是可用的 HTTP 代理（优先常用混合端口 7890 / 7897 / 12450），识别结果显示客户端名（如「SakuraCat · 127.0.0.1:12450」）
- **智能模式的线路行为（原站直连优先）**
  - 无论是否检测到代理，业务请求始终先直连原站点 `https://103.51.147.112:51120`；直连成功时站点/海报/播放器都不经过代理
  - 直连连接层失败时，才自动切换并回退到检测到的系统代理或本机代理；线路确定后 `SiteNetwork.activeProxy` 让海报与 libmpv 播放器跟随同一出口
  - 代理开关变化（系统代理启停或本机代理客户端退出/启动）时自动重新判定线路，关闭代理后自动恢复原站直连
  - 应用内检查更新 / 下载更新包同样使用代理自动识别结果（系统代理或本机代理客户端），失败回退直连
- **网络诊断与设置页**
  - 诊断报告新增代理来源与客户端名：明确显示「系统代理（已开启）」或「本机代理 SakuraCat · 127.0.0.1:12450（系统代理未开启）」，并在直连/代理均超时时说明「可能是站点服务器或线路暂时故障，与代理开关无关」
  - 设置页「网络与代理」显示自动识别结果，说明智能模式「优先直连原站点 → 识别到代理时回退该代理 → 关闭代理恢复直连」
- 单测新增 `test/i12_proxy_detect_test.dart` 9 条（netstat/tasklist 解析、客户端名识别、候选端口筛选与排序、端口验证挑选、假代理探测、本机代理 vs 系统代理诊断结论）；`flutter analyze` 无问题，`flutter test` 共 83 条全过
- 本机实测（2026-12-26 19:5x）：系统代理开启时识别为「系统代理 127.0.0.1:12450」；绕过系统代理开关直接跑本机快照识别，准确得到「本机代理（SakuraCat）127.0.0.1:12450」；网络诊断同时探测直连与代理站点（当前站点仍超时，见 I10/I11 说明）

## I13 新增（Windows 改为本地安装版：自定义安装路径 / 可选开机自启 / 数据统一在安装目录 / 原地静默升级）

> 说明：I2–I12 章节中提到的 `%APPDATA%\kekys` 是当时的便携版数据路径；**I13 起 Windows 统一改为 `<安装目录>\TVKingData`**，首次启动会自动迁移旧数据。用户数据目录不叫 `data`，避免与 Flutter Windows 运行时自带的 `data\`（`app.so` / `flutter_assets`）混在一起。

- 版本 `1.5.3+13`；Windows 发布资产改为 Inno Setup 安装包 **`TVKing-Setup-v1.5.3.exe`**（不再发布单文件免安装 exe）
- **安装向导**（`windows/installer/TVKing.iss` + 官方简体中文语言包 `windows/installer/ChineseSimplified.isl`）
  - **可指定安装路径**：默认 `%LOCALAPPDATA%\Programs\TVKing`，向导「选择目标位置」页可改成任意当前用户可写目录（如 `D:\TV King`）
  - 采用最低权限（`PrivilegesRequired=lowest`），不需要管理员权限，安装完成后当前用户拥有目录写权限，保证应用内静默升级不弹 UAC
  - **可选开机自启动**：任务页「登录 Windows 后自动启动 TV King」默认不勾选，勾选后写入 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`，卸载时自动清理；同时可选创建桌面快捷方式（默认勾选），始终创建开始菜单快捷方式
  - 覆盖升级通过 `UsePreviousTasks=yes` 保留用户上次的桌面快捷方式与开机自启选择
  - 安装结束后可立即启动 TV King；静默升级时由 `[Run]` 的 `postinstall` 项自动拉起新版
- **所有运行数据统一存放在 `<安装目录>\TVKingData`**（`lib/core/app_paths.dart`）
  - 目录布局：`TVKingData\state.json`（收藏 / 历史 / 设置 / 线路模式）、`TVKingData\window.json`（窗口位置）、`TVKingData\logs\app.log`（运行日志）、`TVKingData\updates\`（更新包临时目录）
  - Windows 安装目录由 `kekys.exe` 所在目录（`Platform.resolvedExecutable` 的父目录）确定；`WindowMemory` 改走 `AppPaths.windowFile`，不再单独硬编码 `%APPDATA%`
  - **旧数据迁移**：首次从旧便携版升级启动时，自动把旧 `%APPDATA%\kekys\state.json` 与 `window.json` 复制到 `<安装目录>\TVKingData`（新目录已存在同名文件不覆盖；旧文件保留不删，旧日志不搬）；启动日志记录迁移结果
  - 安装包文件列表不包含 `TVKingData`，升级/覆盖安装不会覆盖用户数据；卸载时若 `TVKingData` 内有用户数据也会保留
  - 设置与关于弹窗显示新的安装目录 / 数据目录 / 日志路径，并可直接打开目录
- **应用内升级改走安装包静默覆盖原安装目录**（`lib/core/updater.dart`）
  - `parseLatestRelease(platform: 'windows')` 只识别 `TVKing-Setup-v*.exe`；更新包下载到 `<安装目录>\TVKingData\updates\`
  - 下载后校验体积 ≥1 MB 且以 PE `MZ` 开头，并预检查当前安装目录可写
  - 启动安装包参数：`/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS /DIR=<当前安装目录>`，随后当前进程退出；安装器覆盖原路径并自动启动新版；下次启动清理 `TVKingData\updates` 残留
  - `UsePreviousTasks=yes` 保留开机自启选择，`RestartApplications=no` 避免与 `postinstall` 重复启动
- **移除单文件便携启动器**：删除 `windows/launcher/TVKingLauncher.cs`、I11 的入口 exe 同步逻辑与 `test/i11_launcher_sync_test.dart`；`windows-release.yml` 不再用 `csc.exe` 编译单文件 exe，改为在 GitHub Actions 上用 Inno Setup 6.5+ 编译安装包（runner 版本过旧时自动 `choco` 安装/升级），输出 `dist\TVKing-Setup-v<版本>.exe`
- **首次迁移说明**：v1.5.2 及更早版本的更新器只识别旧资产 `TVKing-win-x64-v*.exe`，因此从旧便携版升级到 v1.5.3 需**手动下载一次** `TVKing-Setup-v1.5.3.exe` 安装；安装后旧数据自动迁移，桌面旧 `TVKing-win-x64-v1.5.2.exe` 与 `%LOCALAPPDATA%\TVKing` 旧释放目录可自行删除。从 v1.5.3 起，后续版本可在软件内「检查更新 → 下载并安装更新」自动完成原地覆盖升级
- 单测：`test/i7_core_test.dart` 更新为安装包选包/校验/静默参数；新增 `test/i13_installer_test.dart` 7 条（数据目录纯函数、安装目录创建、旧数据迁移且不删旧文件、已有文件不覆盖/旧目录缺失、Inno 脚本约束、工作流一致性、版本号同步）；`flutter analyze` 无问题，`flutter test` 共 82 条全过
- Android 流程不变：仍为 `kekys-android-v*.apk`，应用内更新调起系统安装器，签名密钥与 Secrets 不变
- **v1.5.3 构建与验证记录**（release run `51951386632`，commit `9dd423d`）
  - Windows 安装包 `TVKing-Setup-v1.5.3.exe`：25,489,723 字节，sha256 `69791bfa6927db77773cce693c77340bf1a87d10b162af4b410511827eb93a61`，ProductVersion `1.5.3`
  - Android APK `kekys-android-v1.5.3.apk`：96,230,323 字节，sha256 `9648d4d922395f3006ceaefe5fdcb1bc1f2e7f577796dc82d232f2bdc66ae3fb`，V2 签名证书 SHA-256 `24fc50ea069cbe0edd3d0ea8b44abd2df1c6e2c1cb3a6371f446aed15eae8a91` 未变
  - 安装包已在隔离临时目录验证：静默安装到含空格路径、autostart 注册表项、旧 `%APPDATA%\kekys` 数据迁移到 `<安装目录>\TVKingData`、运行中按更新器参数静默覆盖原目录并自动重启新版（数据/自启动保留、`updates\` 启动后清空）、卸载清理快捷方式与自启动值并保留用户数据
  - GitHub Release：https://github.com/IBUSHIVIP/TV-King/releases/tag/v1.5.3

## 发布流程（只走 GitHub）

1. 修改 `pubspec.yaml` 的 `version`（如 `1.5.4+14`），同步 `lib/core/app_info.dart` 的 `kAppVersion` / `kAppBuild`；如需改安装脚本默认版本号，同步 `windows/installer/TVKing.iss` 顶部 `AppVersion`（CI 会用 `/DAppVersion=<pubspec版本>` 覆盖）
2. 本地只跑检查：`flutter analyze`、`flutter test`（本地不打包，Windows / Android 都不打）
3. `git add -A && git commit -m "..." && git push origin main`
4. 打标签并推送：`git tag -a v1.5.4 -m "TV King v1.5.4" && git push origin v1.5.4`
5. 在 GitHub Actions 等「Windows & Android Release」跑完（`build-windows` → `build-android`），去 Releases 下载：
   - Windows：`TVKing-Setup-v1.5.4.exe`（安装包，双击安装，向导可选安装目录与是否开机自启）
   - Android：`kekys-android-v1.5.4.apk`
6. Android 安装：手机允许「安装未知来源应用」后直接安装；同签名密钥下新版本可直接覆盖升级（不用卸载旧版）
7. Windows 旧安装版升级：打开软件 → 右上角齿轮「设置与关于」→ 检查更新 →「下载并安装更新」，自动下载安装包、静默覆盖当前安装目录并重启，数据与开机自启选择保留
   - 注意：**v1.5.2 与更早的便携版首次升级到 v1.5.3 必须手动下载安装包**（旧更新器不识别 `TVKing-Setup-v*.exe`）；从 v1.5.3 起恢复软件内更新

> 仓库 Secrets 里保存了 Android 发布签名（`ANDROID_KEYSTORE_BASE64` / `ANDROID_KEYSTORE_PASSWORD` / `ANDROID_KEY_ALIAS` / `ANDROID_KEY_PASSWORD`）。**不要删除或覆盖它们**，否则以后构建出的 APK 签名不一致，无法覆盖安装。

> 当前机器直连 GitHub 不稳定，必要时给 git 命令临时加 `-c http.proxy=http://127.0.0.1:12450`（SakuraCat / Clash 混合端口）；这只是访问 GitHub 用。运行客户端不再要求关闭系统代理（I10 起支持直连优先、失败走系统代理），但站点仅对国内 IP 开放，代理出口需为国内或把站点设为直连。

## 目录结构

```
lib/
  core/site_client.dart      HTTP 客户端：I10 智能直连/代理回退（三种线路模式）、I12 默认使用代理自动识别、跳过证书、内存缓存、请求日志
  core/network_route.dart    I10 线路模式、Windows 系统代理检测、代理串规范化、SiteNetwork 当前出口、尝试顺序；I12 ProxyAutoDetector（系统代理 + 本机代理客户端扫描/端口验证）
  core/network_diagnostics.dart I10/I12 直连/代理出口 IP 与站点探测、区分系统代理与本机代理的诊断结论（纯函数）
  core/models.dart           数据模型
  core/local_store.dart      I2–I4：线路统计/观看进度/倍速音量/搜索历史/收藏（I13 起 Windows 为 <安装目录>\TVKingData\state.json）；I7 主题；I10 线路模式
  core/app_info.dart         I5：应用名 / 版本号 / 仓库地址（与 pubspec.yaml 同步）
  core/app_log.dart          I5：日志落盘（logs\app.log，1 MB 轮转，保留 3 份；I13 起位于 <安装目录>\TVKingData\logs）
  core/network_check.dart    I5：出口 IP 自检（ipip.net 文本/JSON 解析、大陆/境外判定）；I10 支持经指定代理检测
  core/window_memory.dart    I5：窗口位置/尺寸/最大化记忆（dart:ffi 调 user32.dll，window.json；I13 走 AppPaths.windowFile）；I8：播放页无边框全屏
  core/window_theme.dart     I8：Windows 标题栏跟随主题（dart:ffi 调 dwmapi.dll）
  core/app_paths.dart        I6/I13：平台数据目录（Windows <安装目录>\TVKingData，首次迁移旧 %APPDATA%\kekys 数据；Android 应用私有目录）
  core/updater.dart          I7/I13：应用内升级（检查 Release / 下载 / Windows 静默运行 Inno 安装包覆盖原安装目录 / Android 调起安装器）
  data/site_parser.dart      站点 HTML 解析（选择器集中在本文件，改版只改这里）
  data/site_repository.dart  业务入口（频道/搜索/详情/播放地址）
  ui/theme.dart              I6/I8：深浅色语义色板、字号刻度、网格分档、圆角刻度、主题构建
  ui/home_page.dart          首页（频道 Tab + 搜索 + 搜索历史 + 海报网格 + 收藏/历史入口，双端响应式）
  ui/show_page.dart          I3：影视库筛选页（条件 chips + 网格 + 翻页）
  ui/library_page.dart       I4：我的片库（收藏 / 观看历史 / 一键续播 / 清空历史）
  ui/detail_page.dart        详情页（自动选线 + 续播横幅 + 线路成功率 + 收藏 + 线路/选集）
  ui/player_page.dart        播放页（自动换线 + 连播 + 倍速/音量 + 断点续播 + 快捷键 + 顶部控制栏/全屏）
  ui/settings_dialog.dart    I7/I10/I12/I13：设置与关于（外观主题 / 网络与代理 / 代理自动识别状态与网络诊断 / 检查更新与下载进度 / 安装版数据目录）
  ui/network_diagnostics_dialog.dart I10/I12：网络诊断对话框（自动识别代理、结论卡、明细区分系统代理/本机代理）
  ui/widgets/common.dart     海报卡片、骨架屏、加载/错误/空态
  ui/widgets/player_controls.dart  I8：播放页顶部悬浮圆角控制栏（宽屏两行 / 窄屏三行）
  assets/branding/           I8：TV King SVG 原图与 512px 品牌图标 PNG
android/                     I6：Android 工程（只在 GitHub Actions 打包）
windows/installer/TVKing.iss  I13：Inno Setup 安装脚本（自定义安装路径 / 可选开机自启 / 快捷方式 / 数据目录 / 静默覆盖升级）
windows/installer/ChineseSimplified.isl  I13：安装向导简体中文语言包（来自 Inno Setup 官方仓库）
tool/smoke.dart              主链路冒烟脚本（不启动 UI）
tool/show_smoke.dart         I3：影视库筛选/翻页冒烟脚本
test/site_parser_test.dart   解析器单元测试（5 条）
test/local_store_test.dart   本地状态单元测试（8 条，含收藏/观看历史/线路成功率）
test/i5_core_test.dart       I5 单元测试（11 条：IP 自检解析/判定、窗口几何、日志落盘轮转）
test/theme_test.dart         I6 单元测试（11 条：深浅色对比度 ≥4.5:1、主题扩展、控件高度、网格分档）
test/i7_core_test.dart       I7/I9/I13 单元测试（11 条：版本比较、Release 选包（I13 只挑 TVKing-Setup-v*.exe）、大小格式化、主题设置持久化、安装包 PE 校验与静默安装参数）
test/player_controls_test.dart  I8 控制栏 Widget 测试（4 条：圆角刻度、宽屏回调、窄屏不溢出、末集/全屏/无时长态）
test/i10_network_test.dart   I10 单元测试（16 条：代理串规范化、线路模式、自动回退、503 不重试、代理优先回退、失败文案、持久化、6 种诊断结论）
test/i12_proxy_detect_test.dart I12 代理自动识别测试（9 条：netstat/tasklist 解析、客户端名、候选端口排序、端口验证、假代理探测、本机代理诊断结论）
test/i13_installer_test.dart I13 安装版测试（7 条：安装目录\TVKingData 路径与创建、旧数据迁移不删旧文件、已有文件不覆盖/旧目录缺失、Inno 脚本约束、工作流一致性、版本号同步）
.github/workflows/ci.yml               CI：analyze + test
.github/workflows/windows-release.yml  Windows & Android 发布：tag 触发构建 + Inno Setup 安装包 / apk + GitHub Release
```

## 环境与构建

前置：Flutter 3.50.4（`C:\src\flutter`）、VS 2022 生成工具 + Windows SDK 10.0.26100。

> 工程路径含中文（如 `影视`）时 Flutter 的本地 Windows 构建链可能报 `app.dill` 读取失败。当前工作区在 `C:\Users\16515\Desktop\影视\kekys`，本地只跑 `flutter analyze` / `flutter test`；Windows 正式构建只在 GitHub Actions（英文路径）执行。

国内镜像环境变量（已写入用户环境变量）：

```powershell
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:Path += ';C:\src\flutter\bin'
```

旧版本常用命令（本地不打包，发布包一律由 GitHub Actions 产出）：

```powershell
flutter pub get
flutter run -d windows            # 调试运行（需要本地调试时用）
dart run tool/smoke.dart          # 主链路冒烟（频道/搜索/详情/m3u8）
dart run tool/show_smoke.dart     # 影视库筛选/翻页冒烟
flutter test                      # 解析器 + 本地状态 + I5–I13 全量单测（82 条）
flutter analyze
```

> Android 构建只发生在 GitHub Actions（`.github/workflows/windows-release.yml` 的 `build-android` job），本地不执行 `flutter build apk`。本机无需安装 Android SDK。

## 构建注意事项

1. **国内 IP 与代理（I10/I12）**：站点只对国内 IP 开放。客户端默认「智能」线路：始终优先直连原站点并跳过证书校验；直连失败时，自动识别 Windows 系统代理，或系统代理开关未开时自动识别正在运行的本机代理客户端（SakuraCat / Clash 等回环代理端口），改走该代理，海报与 libmpv 播放器同步跟随；关闭代理后自动恢复原站直连。设置页可切「始终直连 / 系统代理优先」并运行「网络诊断」。若代理为 TUN / 全局模式且出口为境外 IP，系统层会接管流量，请在代理客户端为 `103.51.147.112` 与播放域名加直连规则。应用内更新通道同样优先使用自动识别到的代理、失败回退直连。
2. **插件符号链接**：`flutter` 在 Windows 上需要为插件建符号链接，要求开启「开发者模式」或在管理员终端构建。本机当前未开开发者模式，已在 `windows/flutter/ephemeral/.plugin_symlinks/` 手动建立了 4 个目录联接（junction）绕过；如果 `flutter clean` 或重建后报 `Building with plugins requires symlink support`，重新执行下面命令或开启开发者模式：
   ```powershell
   $j = Get-Content .flutter-plugins-dependencies -Raw | ConvertFrom-Json
   $sym = 'windows\flutter\ephemeral\.plugin_symlinks'; New-Item -ItemType Directory -Force $sym | Out-Null
   foreach ($p in $j.plugins.windows) { New-Item -ItemType Junction -Path (Join-Path $sym $p.name) -Target $p.path.TrimEnd('\') -ErrorAction SilentlyContinue }
   ```
3. **libmpv / ANGLE 依赖**：`media_kit_libs_windows_video` 首次构建会从 GitHub 下载 `mpv-dev-x86_64-20230924-git-652a1dd.7z`（MD5 `a832ef24b3a6ff97cd2560b5b9d04cd8`）与 `ANGLE.7z`（MD5 `e866f13e8d552348058afaafe869b1ed`）到 `build\windows\x64\`。国内直连 GitHub 会超时，已通过镜像下载并校验通过；若清理了 build 目录需要重新下载，可加前缀 `https://gh-proxy.com/`（即 `https://gh-proxy.com/https://github.com/...`）。
4. **播放器说明**：播放使用 media_kit（libmpv），HLS 与标准 AES-128 加密由 mpv 原生支持，无需额外解密逻辑。

## 免责说明

数据来自第三方聚合站点，仅供个人学习与自用，请勿传播、分发或用于商业用途。