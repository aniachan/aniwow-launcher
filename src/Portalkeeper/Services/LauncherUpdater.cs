using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Threading.Tasks;

namespace Portalkeeper.Services;

public static class LauncherUpdater
{
    public static bool IsUpdateInvocation(string[] args) =>
        Array.IndexOf(args, "--apply-update") >= 0;

    public static async Task<int> RunAsync(string[] args)
    {
        var options = Parse(args);
        if (!options.TryGetValue("pid", out var pidText) ||
            !int.TryParse(pidText, out var parentPid) ||
            !options.TryGetValue("install-dir", out var installDir) ||
            !options.TryGetValue("staged-dir", out var stagedDir) ||
            !options.TryGetValue("launch", out var launchFile))
            return 2;

        try
        {
            await WaitForParentExitAsync(parentPid);
            ApplyStagedUpdate(installDir, stagedDir, launchFile, StartLauncher);
            LauncherUpdateLog.Write("Launcher update applied", installDir);
            return 0;
        }
        catch (Exception ex)
        {
            LauncherUpdateLog.Write("Launcher updater failed", ex.Message);
            return 1;
        }
    }

    internal static void ApplyStagedUpdate(
        string installDirectory,
        string stagedDirectory,
        string launchFile,
        Action<string, string> startLauncher)
    {
        var install = Path.TrimEndingDirectorySeparator(Path.GetFullPath(installDirectory));
        var staged = Path.TrimEndingDirectorySeparator(Path.GetFullPath(stagedDirectory));
        if (!Directory.Exists(install))
            throw new DirectoryNotFoundException("Launcher installation directory is missing.");
        if (!Directory.Exists(staged))
            throw new DirectoryNotFoundException("Staged launcher update is missing.");
        if (!File.Exists(Path.Combine(staged, launchFile)))
            throw new FileNotFoundException("Staged launcher executable is missing.");
        if (Path.GetPathRoot(install)?.Equals(install, StringComparison.OrdinalIgnoreCase) == true)
            throw new InvalidOperationException("Refusing to replace a filesystem root.");

        var parent = Path.GetDirectoryName(install)
            ?? throw new InvalidOperationException("Launcher parent directory is unavailable.");
        var backup = Path.Combine(
            parent,
            $".{Path.GetFileName(install)}.aniwow-backup-{DateTime.UtcNow:yyyyMMddHHmmss}");
        var failed = backup + "-failed";

        // Windows and Wine can briefly retain a handle after the parent process
        // exits (antivirus, shell thumbnailers, or Proton). Retry the directory
        // swap instead of silently leaving the old launcher in place.
        Thread.Sleep(1000);
        MoveDirectoryWithRetry(install, backup);
        try
        {
            try
            {
                MoveDirectoryWithRetry(staged, install);
            }
            catch (IOException)
            {
                LauncherUpdateService.CopyDirectory(staged, install);
                Directory.Delete(staged, true);
            }

            startLauncher(install, launchFile);
        }
        catch
        {
            try
            {
                if (Directory.Exists(install))
                    MoveDirectoryWithRetry(install, failed);
                MoveDirectoryWithRetry(backup, install);
                startLauncher(install, launchFile);
            }
            catch
            {
                // Both the failed-update and backup directories remain available
                // beside the original installation for manual recovery.
            }
            throw;
        }
    }

    private static void StartLauncher(string installDirectory, string launchFile)
    {
        var executable = Path.Combine(installDirectory, launchFile);
        if (!File.Exists(executable))
            throw new FileNotFoundException("Updated launcher executable is missing.");
        var startInfo = new ProcessStartInfo
        {
            FileName = executable,
            WorkingDirectory = installDirectory,
            UseShellExecute = false
        };
        if (OperatingSystem.IsWindows())
            startInfo.CreateNoWindow = true;
        if (Process.Start(startInfo) is null)
            throw new InvalidOperationException("Updated launcher could not start.");
    }

    private static async Task WaitForParentExitAsync(int processId)
    {
        try
        {
            using var process = Process.GetProcessById(processId);
            using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(2));
            await process.WaitForExitAsync(timeout.Token);
        }
        catch (ArgumentException)
        {
            // The old launcher exited before the updater could attach.
        }
        catch (OperationCanceledException)
        {
            throw new TimeoutException("Timed out waiting for the old launcher to exit.");
        }
    }

    private static void MoveDirectoryWithRetry(string source, string destination)
    {
        Exception? lastError = null;
        for (var attempt = 0; attempt < 20; attempt++)
        {
            try
            {
                Directory.Move(source, destination);
                return;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                lastError = ex;
                Thread.Sleep(500);
            }
        }
        throw new IOException(
            $"Could not move '{source}' to '{destination}' after retries.",
            lastError);
    }

    private static System.Collections.Generic.Dictionary<string, string> Parse(string[] args)
    {
        var values = new System.Collections.Generic.Dictionary<string, string>(
            StringComparer.OrdinalIgnoreCase);
        for (var index = 0; index < args.Length - 1; index++)
        {
            if (!args[index].StartsWith("--", StringComparison.Ordinal))
                continue;
            if (args[index].Equals("--apply-update", StringComparison.OrdinalIgnoreCase))
                continue;
            values[args[index][2..]] = args[index + 1];
            index++;
        }
        return values;
    }
}
