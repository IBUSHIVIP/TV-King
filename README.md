# 可可影视（Flutter 桌面客户端 · 个人自用）

Flutter 单代码库，当前进度：**I5 打包发布与自检已完成**（Windows 桌面，发布包由 GitHub Actions 构建）。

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

## 发布流程（只走 GitHub）

1. 修改 `pubspec.yaml` 的 `version`（如 `1.0.1+6`），同步 `lib/core/app_info.dart` 的 `kAppVersion` / `kAppBuild`
2. 本地只跑检查：`flutter analyze`、`flutter test`（本地不打包）
3. `git add -A && git commit -m "..." && git push origin main`
4. 打标签并推送：`git tag -a v1.0.1 -m "可可影视 v1.0.1" && git push origin v1.0.1`
5. 在 GitHub Actions 等「Windows Release」跑完，去 Releases 下载 `kekys-win-x64-v1.0.1.zip`

> 当前机器直连 GitHub 不稳定，必要时给 git 命令临时加 `-c http.proxy=http://127.0.0.1:12450`（Clash 混合端口）；这只是访问 GitHub 用，运行客户端前要关掉代理。

## 目录结构

```
lib/
  core/site_client.dart      HTTP 客户端：findProxy=DIRECT（国内直连）、跳过证书、内存缓存、请求日志
  core/models.dart           数据模型
  core/local_store.dart      I2–I4：线路统计/观看进度/倍速音量/搜索历史/收藏（%APPDATA%\kekys\state.json）
  core/app_info.dart         I5：应用名 / 版本号 / 仓库地址（与 pubspec.yaml 同步）
  core/app_log.dart          I5：日志落盘（logs\app.log，1 MB 轮转，保留 3 份）
  core/network_check.dart    I5：出口 IP 自检（ipip.net 文本/JSON 解析、大陆/境外判定）
  core/window_memory.dart    I5：窗口位置/尺寸/最大化记忆（dart:ffi 调 user32.dll，window.json）
  data/site_parser.dart      站点 HTML 解析（选择器集中在本文件，改版只改这里）
  data/site_repository.dart  业务入口（频道/搜索/详情/播放地址）
  ui/home_page.dart          首页（频道 Tab + 搜索 + 搜索历史 + 海报网格 + 收藏/历史入口）
  ui/show_page.dart          I3：影视库筛选页（条件 chips + 网格 + 翻页）
  ui/library_page.dart       I4：我的片库（收藏 / 观看历史 / 一键续播 / 清空历史）
  ui/detail_page.dart        详情页（自动选线 + 续播横幅 + 线路成功率 + 收藏 + 线路/选集）
  ui/player_page.dart        播放页（自动换线 + 连播 + 倍速/音量 + 断点续播 + 快捷键）
  ui/widgets/common.dart     海报卡片、骨架屏、加载/错误/空态
tool/smoke.dart              主链路冒烟脚本（不启动 UI）
tool/show_smoke.dart         I3：影视库筛选/翻页冒烟脚本
test/site_parser_test.dart   解析器单元测试（5 条）
test/local_store_test.dart   本地状态单元测试（8 条，含收藏/观看历史/线路成功率）
test/i5_core_test.dart       I5 单元测试（11 条：IP 自检解析/判定、窗口几何、日志落盘轮转）
.github/workflows/ci.yml               CI：analyze + test
.github/workflows/windows-release.yml  Windows 发布：tag 触发构建 + 打包 zip + GitHub Release
```

## 环境与构建

前置：Flutter 3.50.4（`C:\src\flutter`）、VS 2022 生成工具 + Windows SDK 10.0.26100。

> 工程路径必须为纯英文（当前 `C:\Users\16515\Desktop\kekys`）。路径含中文（如 `影视`）时 Flutter 的 Windows 构建链会把路径读乱码，报 `app.dill` 读取失败。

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
flutter test                      # 解析器 + 本地状态 + I5 单测（24 条）
flutter analyze
```

## 构建注意事项

1. **国内 IP 直连**：站点只对国内 IP 开放。运行前关闭代理 / 梯子 / TUN；客户端已显式 `findProxy = DIRECT` 并跳过证书校验，不读系统代理。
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