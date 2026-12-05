using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;

namespace Portalkeeper.Services;

public sealed record ClientDownloadProgress(double Percent, string Phase, string Detail);

public sealed record ClientInstallResult(string ClientPath, string ArchivePath);

/// <summary>
/// Resumable AniWoW client download and safe first-run extraction.
/// The archive is never treated as executable content.
/// </summary>
public sealed class ClientDistributionService
{
    private readonly HttpClient _http;

    public ClientDistributionService(HttpClient? http = null)
    {
        _http = http ?? new HttpClient
        {
            Timeout = Timeout.InfiniteTimeSpan
        };
    }

    public async Task<ClientInstallResult> InstallAsync(
        string archiveUrl,
        string parentDirectory,
        long expectedBytes,
        string expectedSha256,
        IProgress<ClientDownloadProgress>? progress = null,
        CancellationToken cancellationToken = default)
    {
        if (!Uri.TryCreate(archiveUrl, UriKind.Absolute, out var archiveUri) ||
            (archiveUri.Scheme != Uri.UriSchemeHttps && archiveUri.Scheme != Uri.UriSchemeHttp))
            throw new InvalidOperationException("The realm client archive URL is invalid.");

        if (string.IsNullOrWhiteSpace(parentDirectory))
            throw new InvalidOperationException("Choose where the AniWoW client should be installed.");

        var parent = Path.GetFullPath(parentDirectory);
        Directory.CreateDirectory(parent);
        if (expectedBytes > 0)
        {
            var drive = new DriveInfo(parent);
            var requiredBytes = checked(expectedBytes * 2 + 2L * 1024 * 1024 * 1024);
            if (drive.AvailableFreeSpace < requiredBytes)
                throw new InvalidOperationException(
                    $"Choose a drive with at least {FormatBytes(requiredBytes)} free. " +
                    "The launcher keeps the resumable archive while extracting the full client.");
        }

        var fileName = Path.GetFileName(archiveUri.LocalPath);
        if (string.IsNullOrWhiteSpace(fileName))
            fileName = "WoW-3.3.5.12340-enUS-client.zip";
        if (!fileName.EndsWith(".zip", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("The realm client archive must be a ZIP file.");

        var archivePath = Path.Combine(parent, fileName);
        var partialPath = archivePath + ".part";

        progress?.Report(new(0, "download", "Connecting to the AniWoW client archive..."));
        await DownloadArchiveAsync(
            archiveUri,
            partialPath,
            expectedBytes,
            progress,
            cancellationToken);

        progress?.Report(new(97, "verify", "Checking the full client SHA-256..."));
        var actualSha256 = await ComputeSha256Async(partialPath, cancellationToken);
        if (!string.IsNullOrWhiteSpace(expectedSha256) &&
            !actualSha256.Equals(expectedSha256, StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidDataException(
                $"The downloaded client failed SHA-256 verification. Expected {expectedSha256}, got {actualSha256}. " +
                "The partial download was retained for inspection.");
        }

        File.Move(partialPath, archivePath, true);
        progress?.Report(new(98, "extract", "Extracting the 3.3.5a client safely..."));

        var staging = Path.Combine(parent, ".aniwow-extract-" + Guid.NewGuid().ToString("N"));
        string? finalPath = null;

        try
        {
            Directory.CreateDirectory(staging);
            ExtractZipSafely(archivePath, staging, cancellationToken);

            cancellationToken.ThrowIfCancellationRequested();
            var wowExecutable = Directory
                .EnumerateFiles(staging, "*", SearchOption.AllDirectories)
                .Where(path => Path.GetFileName(path).Equals("Wow.exe", StringComparison.OrdinalIgnoreCase))
                .OrderBy(path => path.Length)
                .FirstOrDefault();

            if (wowExecutable is null)
                throw new InvalidDataException("The client archive did not contain Wow.exe.");

            var clientRoot = Path.GetDirectoryName(wowExecutable)
                ?? throw new InvalidDataException("The extracted client root could not be determined.");

            finalPath = NextAvailableClientPath(parent);
            Directory.Move(clientRoot, finalPath);

            progress?.Report(new(100, "complete", "The AniWoW client is ready."));
            return new ClientInstallResult(finalPath, archivePath);
        }
        finally
        {
            if (Directory.Exists(staging))
            {
                try { Directory.Delete(staging, true); }
                catch { /* Extraction leftovers are safe to remove on the next repair. */ }
            }

            if (finalPath is not null && Directory.Exists(finalPath))
            {
                try { File.Delete(archivePath); }
                catch { /* The installed client remains usable if cleanup fails. */ }
            }
        }
    }

    private async Task DownloadArchiveAsync(
        Uri archiveUri,
        string partialPath,
        long expectedBytes,
        IProgress<ClientDownloadProgress>? progress,
        CancellationToken cancellationToken)
    {
        var existingBytes = File.Exists(partialPath) ? new FileInfo(partialPath).Length : 0;
        if (expectedBytes > 0 && existingBytes > expectedBytes)
        {
            File.Delete(partialPath);
            existingBytes = 0;
        }

        using var request = new HttpRequestMessage(HttpMethod.Get, archiveUri);
        if (existingBytes > 0)
            request.Headers.Range = new RangeHeaderValue(existingBytes, null);

        using var response = await _http.SendAsync(
            request,
            HttpCompletionOption.ResponseHeadersRead,
            cancellationToken);

        if (response.StatusCode == HttpStatusCode.RequestedRangeNotSatisfiable && expectedBytes == existingBytes)
        {
            progress?.Report(new(96.5, "download", "The resumable download is already complete."));
            return;
        }

        response.EnsureSuccessStatusCode();

        var append = existingBytes > 0 && response.StatusCode == HttpStatusCode.PartialContent;
        if (!append)
            existingBytes = 0;

        var responseBytes = response.Content.Headers.ContentLength ?? 0;
        var totalBytes = expectedBytes > 0
            ? expectedBytes
            : existingBytes + responseBytes;

        await using var remote = await response.Content.ReadAsStreamAsync(cancellationToken);
        await using var local = new FileStream(
            partialPath,
            append ? FileMode.Append : FileMode.Create,
            FileAccess.Write,
            FileShare.Read,
            1024 * 1024,
            FileOptions.Asynchronous | FileOptions.SequentialScan);

        var buffer = new byte[1024 * 1024];
        var downloaded = existingBytes;
        var lastReported = -1;

        while (true)
        {
            var read = await remote.ReadAsync(buffer.AsMemory(0, buffer.Length), cancellationToken);
            if (read == 0)
                break;

            await local.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
            downloaded += read;

            if (totalBytes > 0)
            {
                var percent = Math.Min(96, downloaded * 100d / totalBytes);
                var whole = (int)percent;
                if (whole != lastReported)
                {
                    lastReported = whole;
                    progress?.Report(new(
                        percent,
                        "download",
                        $"Downloading AniWoW client: {percent:0}% ({FormatBytes(downloaded)} of {FormatBytes(totalBytes)})"));
                }
            }
        }

        await local.FlushAsync(cancellationToken);

        var finalSize = new FileInfo(partialPath).Length;
        if (expectedBytes > 0 && finalSize != expectedBytes)
            throw new InvalidDataException(
                $"The client download is {finalSize:N0} bytes; the realm manifest requires {expectedBytes:N0} bytes. " +
                "The partial file was retained so the download can resume.");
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
            var destinationPath = Path.GetFullPath(Path.Combine(destination, entry.FullName));
            var comparison = OperatingSystem.IsWindows()
                ? StringComparison.OrdinalIgnoreCase
                : StringComparison.Ordinal;
            if (!destinationPath.StartsWith(root, comparison))
                throw new InvalidDataException("The client archive contains an unsafe path.");

            var unixMode = (entry.ExternalAttributes >> 16) & 0xFFFF;
            if ((unixMode & 0xF000) == 0xA000)
                throw new InvalidDataException("The client archive contains a symbolic link, which is not allowed.");

            if (string.IsNullOrEmpty(entry.Name))
            {
                Directory.CreateDirectory(destinationPath);
                continue;
            }

            Directory.CreateDirectory(Path.GetDirectoryName(destinationPath)!);
            entry.ExtractToFile(destinationPath, false);
        }
    }

    private static async Task<string> ComputeSha256Async(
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
        var hash = await SHA256.HashDataAsync(stream, cancellationToken);
        return Convert.ToHexString(hash).ToLowerInvariant();
    }

    private static string NextAvailableClientPath(string parent)
    {
        var candidate = Path.Combine(parent, "AniWoW-3.3.5a");
        for (var suffix = 2; Directory.Exists(candidate); suffix++)
            candidate = Path.Combine(parent, $"AniWoW-3.3.5a-{suffix}");
        return candidate;
    }

    private static string FormatBytes(long bytes)
    {
        string[] units = { "B", "KB", "MB", "GB", "TB" };
        var value = (double)bytes;
        var unit = 0;
        while (value >= 1024 && unit < units.Length - 1)
        {
            value /= 1024;
            unit++;
        }
        return $"{value:0.#} {units[unit]}";
    }
}
