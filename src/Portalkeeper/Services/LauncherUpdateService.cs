using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace Portalkeeper.Services;

public sealed record LauncherRelease(
    string Version,
    string Sha256,
    string FileName,
    Uri PackageUri);

public sealed record LauncherUpdateProgress(double Percent, string Status);

public sealed class LauncherUpdateService
{
    public static readonly Uri DefaultManifestUri =
        new("https://wow.nyania.eu:8444/downloads/launcher.json");

    private readonly HttpClient _http;

    public LauncherUpdateService(HttpClient? http = null)
    {
        _http = http ?? new HttpClient
        {
            Timeout = TimeSpan.FromSeconds(12)
        };
    }

    public async Task<LauncherRelease?> CheckAsync(
        string installedVersion,
        CancellationToken cancellationToken = default)
    {
        using var response = await _http.GetAsync(DefaultManifestUri, cancellationToken);
        response.EnsureSuccessStatusCode();
        if ((response.Content.Headers.ContentLength ?? 0) > 1024 * 1024)
            throw new InvalidDataException("Launcher manifest is unexpectedly large.");

        using var document = JsonDocument.Parse(
            await response.Content.ReadAsStringAsync(cancellationToken));
        var root = document.RootElement;
        var version = root.GetProperty("version").GetString() ?? "";
        var sha256 = root.GetProperty("sha256").GetString() ?? "";
        var fileName = root.TryGetProperty("launcherFile", out var fileElement)
            ? fileElement.GetString()
            : "AniWoW-Launcher.zip";
        fileName ??= "AniWoW-Launcher.zip";

        var platform = OperatingSystem.IsWindows() ? "win-x64" : "linux-x64";
        if (root.TryGetProperty("launcherFiles", out var files) &&
            files.ValueKind == JsonValueKind.Object &&
            files.TryGetProperty(platform, out var platformPackage) &&
            platformPackage.ValueKind == JsonValueKind.Object)
        {
            fileName = platformPackage.TryGetProperty("file", out var platformFile)
                ? platformFile.GetString() ?? fileName
                : fileName;
            sha256 = platformPackage.TryGetProperty("sha256", out var platformHash)
                ? platformHash.GetString() ?? sha256
                : sha256;
        }

        if (RealmConfigurationService.CompareVersions(version, installedVersion) <= 0)
            return null;
        if (sha256.Length != 64 || !sha256.All(Uri.IsHexDigit))
            throw new InvalidDataException("Launcher update manifest has an invalid SHA-256.");
        if (Path.GetFileName(fileName) != fileName)
            throw new InvalidDataException("Launcher update manifest has an unsafe filename.");

        var packageUri = new Uri(DefaultManifestUri, fileName);
        if (packageUri.Scheme != Uri.UriSchemeHttps)
            throw new InvalidDataException("Launcher updates must use HTTPS.");
        return new LauncherRelease(version, sha256.ToLowerInvariant(), fileName, packageUri);
    }

    public async Task<bool> StartUpdaterIfAvailableAsync(
        string installedVersion,
        string installDirectory,
        IProgress<LauncherUpdateProgress>? progress = null,
        CancellationToken cancellationToken = default)
    {
        progress?.Report(new(0, "Checking for launcher updates..."));
        LauncherUpdateLog.Write("Checking for updates", installedVersion);
        var release = await CheckAsync(installedVersion, cancellationToken);
        if (release is null)
        {
            LauncherUpdateLog.Write("Launcher is up to date", installedVersion);
            progress?.Report(new(100, "Launcher is up to date."));
            return false;
        }
        LauncherUpdateLog.Write("Update available", release.Version);

        var cacheRoot = Path.Combine(
            Path.GetTempPath(),
            "AniWoW-Launcher-updates",
            release.Version);
        Directory.CreateDirectory(cacheRoot);
        var archivePath = Path.Combine(cacheRoot, release.FileName);
        await DownloadAsync(release.PackageUri, archivePath, progress, cancellationToken);
        LauncherUpdateLog.Write("Update downloaded", release.Version);

        progress?.Report(new(91, "Verifying launcher update..."));
        var actualHash = await Sha256Async(archivePath, cancellationToken);
        if (!actualHash.Equals(release.Sha256, StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("The launcher update failed SHA-256 verification.");
        LauncherUpdateLog.Write("Update hash verified", release.Version);

        var stagingRoot = Path.Combine(cacheRoot, "staged-" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(stagingRoot);
            ExtractZipSafely(archivePath, stagingRoot, cancellationToken);
            var executableName = OperatingSystem.IsWindows() ? "AniWowLauncher.exe" : "AniWowLauncher";
            var stagedExecutable = Directory
                .EnumerateFiles(stagingRoot, executableName, SearchOption.AllDirectories)
                .OrderBy(path => path.Length)
                .FirstOrDefault()
                ?? throw new InvalidDataException("The launcher update did not contain the launcher executable.");
            var stagedDirectory = Path.GetDirectoryName(stagedExecutable)
                ?? throw new InvalidDataException("The launcher update directory could not be determined.");

            var runnerRoot = Path.Combine(cacheRoot, "runner-" + Guid.NewGuid().ToString("N"));
            CopyDirectory(Path.TrimEndingDirectorySeparator(AppContext.BaseDirectory), runnerRoot);
            var runnerExecutable = Path.Combine(runnerRoot, executableName);
            if (!File.Exists(runnerExecutable))
                throw new InvalidOperationException("The launcher update runner is unavailable.");

            progress?.Report(new(97, "Installing launcher update..."));
            var startInfo = new ProcessStartInfo
            {
                FileName = runnerExecutable,
                WorkingDirectory = runnerRoot,
                UseShellExecute = OperatingSystem.IsWindows(),
                CreateNoWindow = true
            };
            startInfo.ArgumentList.Add("--apply-update");
            startInfo.ArgumentList.Add("--pid");
            startInfo.ArgumentList.Add(Environment.ProcessId.ToString());
            startInfo.ArgumentList.Add("--install-dir");
            startInfo.ArgumentList.Add(Path.TrimEndingDirectorySeparator(Path.GetFullPath(installDirectory)));
            startInfo.ArgumentList.Add("--staged-dir");
            startInfo.ArgumentList.Add(stagedDirectory);
            startInfo.ArgumentList.Add("--launch");
            startInfo.ArgumentList.Add(executableName);

            if (Process.Start(startInfo) is null)
                throw new InvalidOperationException("The launcher updater could not start.");
            LauncherUpdateLog.Write("Updater process started", release.Version);
            progress?.Report(new(100, $"Installing AniWoW Launcher {release.Version}..."));
            return true;
        }
        catch
        {
            TryDeleteDirectory(stagingRoot);
            throw;
        }
    }

    private async Task DownloadAsync(
        Uri packageUri,
        string destination,
        IProgress<LauncherUpdateProgress>? progress,
        CancellationToken cancellationToken)
    {
        var partialPath = destination + ".part";
        TryDeleteFile(partialPath);
        using var response = await _http.GetAsync(
            packageUri,
            HttpCompletionOption.ResponseHeadersRead,
            cancellationToken);
        response.EnsureSuccessStatusCode();

        var total = response.Content.Headers.ContentLength ?? 0;
        await using var remote = await response.Content.ReadAsStreamAsync(cancellationToken);
        await using var local = new FileStream(
            partialPath,
            FileMode.Create,
            FileAccess.Write,
            FileShare.None,
            1024 * 1024,
            FileOptions.Asynchronous | FileOptions.SequentialScan);
        var buffer = new byte[1024 * 1024];
        long downloaded = 0;
        var lastPercent = -1;
        while (true)
        {
            var read = await remote.ReadAsync(buffer.AsMemory(), cancellationToken);
            if (read == 0)
                break;
            await local.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
            downloaded += read;
            if (total > 0)
            {
                var percent = Math.Min(90, downloaded * 90d / total);
                var whole = (int)percent;
                if (whole != lastPercent)
                {
                    lastPercent = whole;
                    progress?.Report(new(percent, $"Downloading launcher update: {whole}%"));
                }
            }
        }
        await local.FlushAsync(cancellationToken);
        File.Move(partialPath, destination, true);
    }

    private static void ExtractZipSafely(
        string archivePath,
        string destination,
        CancellationToken cancellationToken)
    {
        var root = Path.GetFullPath(destination) + Path.DirectorySeparatorChar;
        using var archive = ZipFile.OpenRead(archivePath);
        foreach (var entry in archive.Entries)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var target = Path.GetFullPath(Path.Combine(destination, entry.FullName));
            var comparison = OperatingSystem.IsWindows()
                ? StringComparison.OrdinalIgnoreCase
                : StringComparison.Ordinal;
            if (!target.StartsWith(root, comparison))
                throw new InvalidDataException("The launcher update contains an unsafe path.");
            var unixMode = (entry.ExternalAttributes >> 16) & 0xFFFF;
            if ((unixMode & 0xF000) == 0xA000)
                throw new InvalidDataException("The launcher update contains a symbolic link.");
            if (string.IsNullOrEmpty(entry.Name))
            {
                Directory.CreateDirectory(target);
                continue;
            }
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            entry.ExtractToFile(target, false);
            if (!OperatingSystem.IsWindows())
            {
                var fileMode = (UnixFileMode)((entry.ExternalAttributes >> 16) & 0xFFF);
                if (fileMode != 0)
                    File.SetUnixFileMode(target, fileMode);
            }
        }
    }

    private static async Task<string> Sha256Async(
        string path,
        CancellationToken cancellationToken)
    {
        await using var stream = new FileStream(
            path,
            FileMode.Open,
            FileAccess.Read,
            FileShare.Read,
            1024 * 1024,
            FileOptions.Asynchronous | FileOptions.SequentialScan);
        return Convert.ToHexString(await SHA256.HashDataAsync(stream, cancellationToken))
            .ToLowerInvariant();
    }

    internal static void CopyDirectory(string source, string destination)
    {
        Directory.CreateDirectory(destination);
        foreach (var directory in Directory.EnumerateDirectories(source, "*", SearchOption.AllDirectories))
            Directory.CreateDirectory(Path.Combine(destination, Path.GetRelativePath(source, directory)));
        foreach (var file in Directory.EnumerateFiles(source, "*", SearchOption.AllDirectories))
            File.Copy(file, Path.Combine(destination, Path.GetRelativePath(source, file)), true);
    }

    private static void TryDeleteDirectory(string path)
    {
        try
        {
            if (Directory.Exists(path))
                Directory.Delete(path, true);
        }
        catch
        {
            // The next launch's cleanup can remove an abandoned staging directory.
        }
    }

    private static void TryDeleteFile(string path)
    {
        try
        {
            if (File.Exists(path))
                File.Delete(path);
        }
        catch
        {
            // A failed partial download is harmless and can be replaced next launch.
        }
    }
}
