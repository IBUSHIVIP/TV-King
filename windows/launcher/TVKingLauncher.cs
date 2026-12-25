// TV King Windows 单文件免安装版启动器。
//
// GitHub Actions 在打包时把 Flutter 的 Release 目录压成 app.zip，连同 version.txt
// 一起作为资源嵌入本程序，编译成唯一可下载的 TVKing-win-x64-v*.exe。
//
// 运行逻辑：
//   1. 首次启动（或版本变化）时把内嵌 app.zip 解压到 %LOCALAPPDATA%\TVKing\versions\<版本>\；
//   2. 启动其中的 kekys.exe（Flutter 主程序，数据仍保存在 %APPDATA%\kekys）；
//   3. 再次启动同一版本时跳过解压，直接启动；
//   4. 应用内升级时由新版单文件 exe 带 --wait-pid <旧进程PID> 启动：
//      等旧 TV King 退出后解压新版本并启动，随后清理旧版本目录。
//
// 兼容性：使用 .NET Framework 4.x 自带的 C# 5 语法与 System.IO.Compression，
// 由 csc.exe 直接编译，不依赖任何第三方组件。
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Text;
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
                                StartInnerApp(exePath, targetDir);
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
                StartInnerApp(exePath, targetDir);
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

        private static void StartInnerApp(string exePath, string workingDir)
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = exePath;
            psi.WorkingDirectory = workingDir;
            psi.UseShellExecute = false;
            Process.Start(psi);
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