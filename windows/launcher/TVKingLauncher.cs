// TV King Windows 单文件免安装版启动器。
//
// GitHub Actions 在打包时把 Flutter 的 Release 目录压成 app.zip，连同 version.txt
// 一起作为资源嵌入本程序，编译成唯一可下载的 TVKing-win-x64-v*.exe。
//
// 运行逻辑：
//   1. 首次启动（或版本变化）时把内嵌 app.zip 解压到 %LOCALAPPDATA%\TVKing\versions\<版本>\；
//   2. 启动其中的 kekys.exe（Flutter 主程序，数据仍保存在 %APPDATA%\kekys）；
//   3. 再次启动同一版本时跳过解压，直接启动；
//   4. 应用内升级时由新版单文件 exe 带 --update --wait-pid <旧进程PID> 启动：
//      等旧 TV King 退出后解压新版本并启动，随后清理旧版本目录。
//   5. I11：把入口启动器路径通过环境变量 TVKING_LAUNCHER_EXE 传给内层应用，
//      供应用内更新时替换桌面/原位置的单文件 exe；
//      旧版（v1.5.0 及更早）从 updates 目录拉起新版时，本启动器会尝试把桌面上的
//      旧版 TVKing-win-x64-v*.exe 同步替换成当前版本，避免桌面旧 exe 把版本拉回去。
//
// 兼容性：使用 .NET Framework 4.x 自带的 C# 5 语法与 System.IO.Compression，
// 由 csc.exe 直接编译，不依赖任何第三方组件。
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("TV King")]
[assembly: AssemblyDescription("TV King PC 客户端（单文件免安装版）")]
[assembly: AssemblyCompany("TV King")]
[assembly: AssemblyProduct("TV King")]
[assembly: AssemblyCopyright("Personal use only")]

namespace TVKing
{
    internal static class Program
    {
        private const string InnerExe = "kekys.exe";
        private const string ReadyFile = ".ready";
        private const int WaitOldProcessMs = 30000;

        /// <summary>内层 Flutter 应用读取：用户实际双击的入口单文件 exe 完整路径。</summary>
        private const string LauncherEnvName = "TVKING_LAUNCHER_EXE";

        /// <summary>测试/绿色部署时覆盖桌面目录（默认系统桌面）。</summary>
        private const string DesktopOverrideEnv = "TVKING_SYNC_DESKTOP_DIR";

        [STAThread]
        private static int Main(string[] args)
        {
            try
            {
                string version = ReadResourceText("version.txt").Trim();
                if (version.Length == 0)
                {
                    throw new InvalidOperationException("内嵌版本号缺失，文件可能已损坏。");
                }

                int waitPid = ParseWaitPid(args);
                // 先读旧进程路径（从 %LOCALAPPDATA%\TVKing\versions\<版本>\kekys.exe 推断旧版本号），再等它退出。
                string oldProcessPath = waitPid > 0 ? TryGetProcessPath(waitPid) : null;
                if (waitPid > 0)
                {
                    WaitForProcessExit(waitPid, WaitOldProcessMs);
                    // 给旧进程一点时间释放 DLL / 日志句柄。
                    Thread.Sleep(350);
                }

                string root = ResolveRootDir();
                string versionsDir = Path.Combine(root, "versions");
                string safeVersion = SanitizeVersion(version);
                string targetDir = Path.Combine(versionsDir, safeVersion);
                string exePath = Path.Combine(targetDir, InnerExe);

                if (!IsReady(targetDir, version))
                {
                    Directory.CreateDirectory(versionsDir);
                    string stageDir = Path.Combine(
                        versionsDir,
                        ".staging-" + Process.GetCurrentProcess().Id + "-" +
                        DateTime.UtcNow.Ticks);
                    if (Directory.Exists(stageDir))
                    {
                        TryDeleteDirectory(stageDir);
                    }
                    Directory.CreateDirectory(stageDir);
                    try
                    {
                        ExtractPayload(stageDir);
                        if (!File.Exists(Path.Combine(stageDir, InnerExe)))
                        {
                            throw new InvalidOperationException(
                                "安装包内容异常（缺少 " + InnerExe + "），文件可能已损坏，请重新下载。");
                        }
                        File.WriteAllText(Path.Combine(stageDir, ReadyFile), version, Encoding.UTF8);
                        if (Directory.Exists(targetDir))
                        {
                            // 极端情况：另一个启动器刚好先完成解压。
                            if (IsReady(targetDir, version))
                            {
                                TryDeleteDirectory(stageDir);
                                string launcherReady = ResolveEffectiveLauncher(root, args, version, oldProcessPath);
                                Log(root, "启动 version=" + version + " innerLauncher=" + (launcherReady ?? "(未传)"));
                                StartInnerApp(exePath, targetDir, launcherReady);
                                CleanupOldVersions(versionsDir, safeVersion);
                                return 0;
                            }
                            TryDeleteDirectory(targetDir);
                        }
                        try
                        {
                            Directory.Move(stageDir, targetDir);
                        }
                        catch (IOException)
                        {
                            // 并发启动时目标目录可能已被另一实例移动完成。
                            if (!IsReady(targetDir, version))
                            {
                                throw;
                            }
                            TryDeleteDirectory(stageDir);
                        }
                    }
                    catch
                    {
                        TryDeleteDirectory(stageDir);
                        throw;
                    }
                }

                if (!File.Exists(exePath))
                {
                    throw new FileNotFoundException("找不到主程序：" + exePath);
                }

                string effectiveLauncher = ResolveEffectiveLauncher(root, args, version, oldProcessPath);
                Log(root, "启动 version=" + version + " innerLauncher=" + (effectiveLauncher ?? "(未传)"));
                StartInnerApp(exePath, targetDir, effectiveLauncher);
                CleanupOldVersions(versionsDir, safeVersion);
                return 0;
            }
            catch (Exception ex)
            {
                MessageBox.Show(
                    "TV King 启动失败：\r\n\r\n" + ex.Message,
                    "TV King",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return 1;
            }
        }

        /// <summary>测试或绿色部署时可用 TVKING_LAUNCHER_HOME 覆盖数据目录。</summary>
        private static string ResolveRootDir()
        {
            string custom = Environment.GetEnvironmentVariable("TVKING_LAUNCHER_HOME");
            if (!string.IsNullOrEmpty(custom))
            {
                return custom;
            }
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            return Path.Combine(local, "TVKing");
        }

        /// <summary>
        /// 计算要传给内层应用的入口 exe 路径。
        /// 正常从桌面 / 用户文件夹启动：入口就是自己；
        /// 从 %APPDATA%\kekys\updates\ 临时目录以 --update 启动（旧版更新流程）：尝试把桌面旧版同步替换为当前版本，
        /// 同步成功则把桌面新文件路径传下去，以后更新都替换桌面 exe；同步失败则不传临时路径。
        /// </summary>
        private static string ResolveEffectiveLauncher(
            string root, string[] args, string version, string oldProcessPath)
        {
            string self = CurrentExePath();
            if (string.IsNullOrEmpty(self))
            {
                return null;
            }
            string fullSelf = Path.GetFullPath(self);
            if (!IsInUpdatesDir(fullSelf))
            {
                return fullSelf;
            }
            if (!HasArg(args, "--update"))
            {
                return null;
            }
            try
            {
                string synced = TrySyncDesktopLauncher(root, fullSelf, version, oldProcessPath);
                if (!string.IsNullOrEmpty(synced))
                {
                    Log(root, "已同步桌面启动器: " + synced);
                    return synced;
                }
                Log(root, "未找到可同步的桌面旧版启动器");
            }
            catch (Exception ex)
            {
                Log(root, "同步桌面启动器失败: " + ex.Message);
            }
            return null;
        }

        private static bool IsInUpdatesDir(string fullPath)
        {
            string normalized = fullPath.Replace('/', '\\');
            return normalized.IndexOf("\\kekys\\updates\\", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        /// <summary>
        /// 在桌面寻找旧版 TV King 单文件启动器并替换为当前启动器。
        /// 仅在「只有一个可确认的旧版候选」或「能按旧进程版本精确匹配到唯一文件」时动手。
        /// 返回桌面上的新文件路径；没有可同步文件时返回 null。
        /// </summary>
        private static string TrySyncDesktopLauncher(
            string root, string selfPath, string version, string oldProcessPath)
        {
            string desktop = Environment.GetEnvironmentVariable(DesktopOverrideEnv);
            if (string.IsNullOrEmpty(desktop))
            {
                desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            }
            if (string.IsNullOrEmpty(desktop) || !Directory.Exists(desktop))
            {
                return null;
            }
            string newShort = ShortVersion(version);
            if (newShort.Length == 0)
            {
                return null;
            }
            string newName = "TVKing-win-x64-v" + newShort + ".exe";
            string target = Path.Combine(desktop, newName);

            string[] files;
            try
            {
                files = Directory.GetFiles(desktop, "TVKing-win-x64-v*.exe");
            }
            catch
            {
                return null;
            }

            List<string> older = new List<string>();
            for (int i = 0; i < files.Length; i++)
            {
                string full = Path.GetFullPath(files[i]);
                if (string.Equals(full, Path.GetFullPath(selfPath), StringComparison.OrdinalIgnoreCase))
                {
                    continue;
                }
                if (IsOlderTvKingLauncher(full, newShort))
                {
                    older.Add(full);
                }
            }

            string chosen = null;
            if (older.Count == 1)
            {
                chosen = older[0];
            }
            else if (older.Count > 1)
            {
                string oldShort = ExtractOldShortVersion(oldProcessPath);
                if (!string.IsNullOrEmpty(oldShort))
                {
                    List<string> exact = new List<string>();
                    for (int i = 0; i < older.Count; i++)
                    {
                        if (FileMatchesVersion(older[i], oldShort))
                        {
                            exact.Add(older[i]);
                        }
                    }
                    if (exact.Count == 1)
                    {
                        chosen = exact[0];
                    }
                }
                if (chosen == null)
                {
                    Log(root, "桌面有多个旧版启动器，无法确定替换哪一个，跳过同步");
                    return null;
                }
            }

            if (chosen == null)
            {
                // 桌面已经是当前版本（例如上一次已同步成功）时，直接把它作为入口。
                if (File.Exists(target) && IsTvKingLauncher(target))
                {
                    return target;
                }
                return null;
            }

            if (string.Equals(chosen, target, StringComparison.OrdinalIgnoreCase))
            {
                return target;
            }

            // 先复制到桌面临时文件，再复制覆盖目标；最后删除旧版文件。
            string tmp = Path.Combine(desktop, ".tvking-sync-" + Process.GetCurrentProcess().Id + ".tmp");
            try
            {
                File.Copy(selfPath, tmp, true);
                File.Copy(tmp, target, true);
            }
            finally
            {
                TryDeleteFile(tmp);
            }

            if (!TryDeleteFile(chosen))
            {
                Log(root, "新版已放到桌面，但旧版启动器删除失败（可能被占用）: " + chosen);
            }
            return target;
        }

        private static bool IsTvKingLauncher(string path)
        {
            try
            {
                if (!File.Exists(path))
                {
                    return false;
                }
                FileVersionInfo vi = FileVersionInfo.GetVersionInfo(path);
                return string.Equals(
                    (vi.ProductName ?? string.Empty).Trim(),
                    "TV King",
                    StringComparison.OrdinalIgnoreCase);
            }
            catch
            {
                return false;
            }
        }

        private static bool IsOlderTvKingLauncher(string path, string newShort)
        {
            try
            {
                if (!IsTvKingLauncher(path))
                {
                    return false;
                }
                Match m = Regex.Match(
                    Path.GetFileName(path),
                    @"^TVKing-win-x64-v(\d+(?:\.\d+)*)\.exe$",
                    RegexOptions.IgnoreCase);
                if (!m.Success)
                {
                    return false;
                }
                List<int> fileVer = ParseDottedVersion(m.Groups[1].Value);
                List<int> newVer = ParseDottedVersion(newShort);
                if (fileVer == null || newVer == null)
                {
                    return false;
                }
                if (CompareVersionLists(fileVer, newVer) >= 0)
                {
                    return false;
                }
                // 用文件属性里的真实版本复核，避免文件被手动改名后误替换。
                FileVersionInfo vi = FileVersionInfo.GetVersionInfo(path);
                List<int> prodVer = ParseDottedVersion(vi.ProductVersion);
                if (prodVer != null && CompareVersionLists(prodVer, newVer) >= 0)
                {
                    return false;
                }
                return true;
            }
            catch
            {
                return false;
            }
        }

        private static bool FileMatchesVersion(string path, string shortVersion)
        {
            try
            {
                List<int> wanted = ParseDottedVersion(shortVersion);
                if (wanted == null)
                {
                    return false;
                }
                Match m = Regex.Match(
                    Path.GetFileName(path),
                    @"^TVKing-win-x64-v(\d+(?:\.\d+)*)\.exe$",
                    RegexOptions.IgnoreCase);
                if (m.Success)
                {
                    List<int> nameVer = ParseDottedVersion(m.Groups[1].Value);
                    if (nameVer != null && CompareVersionLists(nameVer, wanted) == 0)
                    {
                        return true;
                    }
                }
                FileVersionInfo vi = FileVersionInfo.GetVersionInfo(path);
                List<int> prodVer = ParseDottedVersion(vi.ProductVersion);
                return prodVer != null && CompareVersionLists(prodVer, wanted) == 0;
            }
            catch
            {
                return false;
            }
        }

        private static string ExtractOldShortVersion(string processPath)
        {
            if (string.IsNullOrEmpty(processPath))
            {
                return null;
            }
            string normalized = processPath.Replace('/', '\\');
            int idx = normalized.LastIndexOf("\\versions\\", StringComparison.OrdinalIgnoreCase);
            if (idx < 0)
            {
                return null;
            }
            string rest = normalized.Substring(idx + "\\versions\\".Length);
            int slash = rest.IndexOf('\\');
            string dir = slash >= 0 ? rest.Substring(0, slash) : rest;
            return ShortVersion(dir);
        }

        private static string ShortVersion(string full)
        {
            string text = (full ?? string.Empty).Trim();
            if (text.StartsWith("v", StringComparison.OrdinalIgnoreCase))
            {
                text = text.Substring(1);
            }
            int plus = text.IndexOf('+');
            if (plus >= 0)
            {
                text = text.Substring(0, plus);
            }
            return text.Trim();
        }

        private static List<int> ParseDottedVersion(string text)
        {
            string s = (text ?? string.Empty).Trim();
            if (s.StartsWith("v", StringComparison.OrdinalIgnoreCase))
            {
                s = s.Substring(1);
            }
            int cut = s.IndexOfAny(new char[] { '+', '-', ' ' });
            if (cut >= 0)
            {
                s = s.Substring(0, cut);
            }
            if (s.Length == 0)
            {
                return null;
            }
            string[] parts = s.Split('.');
            List<int> nums = new List<int>();
            for (int i = 0; i < parts.Length; i++)
            {
                int value;
                if (!int.TryParse(parts[i], out value) || value < 0)
                {
                    return null;
                }
                nums.Add(value);
            }
            return nums;
        }

        private static int CompareVersionLists(List<int> a, List<int> b)
        {
            int len = Math.Max(a.Count, b.Count);
            for (int i = 0; i < len; i++)
            {
                int x = i < a.Count ? a[i] : 0;
                int y = i < b.Count ? b[i] : 0;
                if (x != y)
                {
                    return x < y ? -1 : 1;
                }
            }
            return 0;
        }

        private static string CurrentExePath()
        {
            try
            {
                string loc = Assembly.GetExecutingAssembly().Location;
                if (!string.IsNullOrEmpty(loc))
                {
                    return loc;
                }
            }
            catch
            {
                // 回退到进程主模块路径。
            }
            try
            {
                using (Process p = Process.GetCurrentProcess())
                {
                    return p.MainModule != null ? p.MainModule.FileName : null;
                }
            }
            catch
            {
                return null;
            }
        }

        private static string TryGetProcessPath(int pid)
        {
            try
            {
                using (Process p = Process.GetProcessById(pid))
                {
                    return p.MainModule != null ? p.MainModule.FileName : null;
                }
            }
            catch
            {
                return null;
            }
        }

        private static bool HasArg(string[] args, string flag)
        {
            if (args == null)
            {
                return false;
            }
            for (int i = 0; i < args.Length; i++)
            {
                if (string.Equals(args[i], flag, StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }
            }
            return false;
        }

        private static int ParseWaitPid(string[] args)
        {
            if (args == null)
            {
                return 0;
            }
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--wait-pid" && i + 1 < args.Length)
                {
                    int pid;
                    if (int.TryParse(args[i + 1], out pid) && pid > 0)
                    {
                        return pid;
                    }
                }
            }
            return 0;
        }

        private static void WaitForProcessExit(int pid, int timeoutMs)
        {
            DateTime deadline = DateTime.UtcNow.AddMilliseconds(timeoutMs);
            while (DateTime.UtcNow < deadline)
            {
                try
                {
                    Process p = Process.GetProcessById(pid);
                    if (p.HasExited)
                    {
                        return;
                    }
                }
                catch (ArgumentException)
                {
                    // 进程已退出。
                    return;
                }
                catch (InvalidOperationException)
                {
                    return;
                }
                Thread.Sleep(200);
            }
        }

        private static string SanitizeVersion(string version)
        {
            StringBuilder sb = new StringBuilder(version.Length);
            for (int i = 0; i < version.Length; i++)
            {
                char c = version[i];
                bool ok = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') ||
                          (c >= 'A' && c <= 'Z') || c == '.' || c == '-' || c == '_' || c == '+';
                sb.Append(ok ? c : '_');
            }
            return sb.ToString();
        }

        private static bool IsReady(string dir, string version)
        {
            try
            {
                string exe = Path.Combine(dir, InnerExe);
                string marker = Path.Combine(dir, ReadyFile);
                if (!File.Exists(exe) || !File.Exists(marker))
                {
                    return false;
                }
                return File.ReadAllText(marker, Encoding.UTF8).Trim() == version;
            }
            catch
            {
                return false;
            }
        }

        private static string ReadResourceText(string name)
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream s = asm.GetManifestResourceStream(name))
            {
                if (s == null)
                {
                    return string.Empty;
                }
                using (StreamReader reader = new StreamReader(s, Encoding.UTF8))
                {
                    return reader.ReadToEnd();
                }
            }
        }

        private static void ExtractPayload(string stageDir)
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream payload = asm.GetManifestResourceStream("app.zip"))
            {
                if (payload == null)
                {
                    throw new InvalidOperationException("安装包内缺少 app.zip 资源。");
                }
                using (ZipArchive zip = new ZipArchive(payload, ZipArchiveMode.Read))
                {
                    string rootFull = Path.GetFullPath(stageDir);
                    if (!rootFull.EndsWith(Path.DirectorySeparatorChar.ToString()))
                    {
                        rootFull += Path.DirectorySeparatorChar;
                    }
                    char sep = Path.DirectorySeparatorChar;
                    foreach (ZipArchiveEntry entry in zip.Entries)
                    {
                        string rel = entry.FullName.Replace('/', sep);
                        if (rel.Length == 0)
                        {
                            continue;
                        }
                        bool isDir = rel.EndsWith(sep.ToString());
                        string dest = Path.GetFullPath(Path.Combine(rootFull, rel));
                        if (!dest.StartsWith(rootFull, StringComparison.OrdinalIgnoreCase))
                        {
                            throw new InvalidOperationException("安装包包含非法路径：" + entry.FullName);
                        }
                        if (isDir)
                        {
                            Directory.CreateDirectory(dest);
                            continue;
                        }
                        string parent = Path.GetDirectoryName(dest);
                        if (!string.IsNullOrEmpty(parent))
                        {
                            Directory.CreateDirectory(parent);
                        }
                        using (Stream input = entry.Open())
                        using (FileStream output = new FileStream(dest, FileMode.Create, FileAccess.Write, FileShare.None))
                        {
                            input.CopyTo(output);
                        }
                        try
                        {
                            File.SetLastWriteTime(dest, entry.LastWriteTime.LocalDateTime);
                        }
                        catch
                        {
                            // 时间戳失败不影响运行。
                        }
                    }
                }
            }
        }

        private static void StartInnerApp(string exePath, string workingDir, string launcherPath)
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = exePath;
            psi.WorkingDirectory = workingDir;
            psi.UseShellExecute = false;
            if (!string.IsNullOrEmpty(launcherPath))
            {
                psi.EnvironmentVariables[LauncherEnvName] = launcherPath;
            }
            Process.Start(psi);
        }

        private static bool TryDeleteFile(string path)
        {
            try
            {
                if (File.Exists(path))
                {
                    File.Delete(path);
                }
                return true;
            }
            catch
            {
                return false;
            }
        }

        private static void Log(string root, string message)
        {
            try
            {
                Directory.CreateDirectory(root);
                string file = Path.Combine(root, "launcher.log");
                if (File.Exists(file) && new FileInfo(file).Length > 128 * 1024)
                {
                    try
                    {
                        File.Delete(file);
                    }
                    catch
                    {
                        // 忽略日志轮转失败。
                    }
                }
                File.AppendAllText(
                    file,
                    DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " " + message + "\r\n",
                    Encoding.UTF8);
            }
            catch
            {
                // 日志失败不影响启动。
            }
        }

        private static void CleanupOldVersions(string versionsDir, string currentVersion)
        {
            try
            {
                string[] dirs = Directory.GetDirectories(versionsDir);
                for (int i = 0; i < dirs.Length; i++)
                {
                    string name = Path.GetFileName(dirs[i]);
                    if (string.Equals(name, currentVersion, StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }
                    TryDeleteDirectory(dirs[i]);
                }
            }
            catch
            {
                // 旧版本正在运行或目录被占用时忽略，下次启动再清理。
            }
        }

        private static void TryDeleteDirectory(string dir)
        {
            try
            {
                if (Directory.Exists(dir))
                {
                    Directory.Delete(dir, true);
                }
            }
            catch
            {
                // 忽略占用 / 权限问题。
            }
        }
    }
}