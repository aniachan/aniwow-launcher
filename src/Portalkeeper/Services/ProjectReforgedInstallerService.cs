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
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace Portalkeeper.Services;

public sealed record EnhancementProgress(double Percent, string Status);

/// <summary>
/// Installs the current Project Reforged 3.3.5 package from its official
/// distribution URLs. Large MPQs are SHA-256 pinned and resumable.
/// </summary>
public sealed class ProjectReforgedInstallerService
{
    private const string Version = "1.6.2";
    private const string PatchBase =
        "https://pub-0f05631d243e4046993fc02ca7be9542.r2.dev/Wrath%20of%20the%20Lich%20King/patches";
    private readonly HttpClient _http;

    private const string OfficialWowPatchMode = "official-patcher";
    private const string BuiltInGlueXmlWowPatchMode = "builtin-gluexml";

    // St0ny patch 19 ("Allow custom GlueXML") in the Project Reforged preset.
    private static readonly (int Offset, byte[] Original, byte[] Patched)[] RequiredWowPatchBytes =
    {
        (0x1F41BF, new byte[] { 0x74 }, new byte[] { 0xEB }),
        (0x415A27, new byte[] { 0x5E, 0x8B, 0xE5, 0x5D, 0xC3 },
            new byte[] { 0xB0, 0x03, 0x5E, 0xC9, 0xC3 }),
        (0x415A3F, new byte[] { 0x01 }, new byte[] { 0x03 }),
        (0x415A95, new byte[] { 0x01 }, new byte[] { 0x03 }),
        (0x415B46, new byte[] { 0x7F }, new byte[] { 0xEB }),
        (0x415B5F, new byte[] { 0x83, 0xC0, 0x03, 0x5E, 0x8B, 0xE5, 0x5D },
            new byte[] { 0xB8, 0x03, 0x00, 0x00, 0x00, 0xEB, 0xED })
    };

    private static readonly ReforgedFile[] MpqFiles =
    {
        new("A", "Characters & NPCs", "patch-A.mpq", 2741796115,
            "10057038884ca0a64c4f6e8c4e01cf08bb95221d022711feaee1c8c63a15a46e"),
        new("B", "Buildings", "patch-B.mpq", 2040887040,
            "dc87b154e0a726b252f6ac444644e6bcd61af2b502169a1b9ec398cf10baacbb"),
        new("C", "Creatures", "patch-C.mpq", 2507501439,
            "92790a8bf2101c7b9a40546cc4419a6c352a281252e320b5bc6edfab720cce86"),
        new("D", "Doodads", "patch-D.mpq", 3320209984,
            "94bdda99629bd2d34aa7a2aacc288e6a035c6a39b7804dd9f4eef3d224bb3685"),
        new("E", "Environment", "patch-E.mpq", 2165242300,
            "a53cad731fb38332946274d63796e4acfaf9b02475a4fcfe13eb2321ef9a364a"),
        new("G", "Gear & Weapons", "patch-G.mpq", 3389940975,
            "3e1f7ba35e8af63c75cf8729b811b117b87208a5c8fa4369104c13683d5c1bd8"),
        new("I", "Interface", "patch-I.mpq", 433079988,
            "df91e1f9bf00ba5cc6623a3925076ce0adadbfafd29675e920b2e0985de65c89"),
        new("M", "Maps & Loading Screens", "patch-M.mpq", 2892452324,
            "2c21a613ab01d84431a8bcb4c5e749ae2153035be8ddc5a967f4d58ae86de42d"),
        new("N", "Darker Nights", "patch-N.mpq", 4157956,
            "12172adc41540b67522cf3bd8abdeb9665a4647270fd2cdc99c84be43fa45362"),
        new("P", "Spell Effects", "patch-P.mpq", 84762646,
            "be180f2db40d362a5c689c9f882ffbe0b613df19c93f1dc3fcd3ca6f71d506dd"),
        new("S", "Sounds & Music", "patch-S.mpq", 412728257,
            "714ca7403876e10bb53cde8acf3184bf9c8a0698596bb855ddfc75eceb8205c6"),
        new("U", "Upright Orcs", "patch-U.mpq", 34909503,
            "aedea9310d88967bce9534c1527a5c5f2aa70ec3b0d29ad8e323b86a6176de90")
    };

    private static readonly ReforgedFile Patcher =
        new("patcher", "WoW EXE Patcher",
            "https://github.com/Raz0r1337/St0nys-AIO-WoW-EXE-Patcher/releases/download/v2026.10.24.2/St0nys-AIO-WoW-EXE-Patcher-2026.10.24.2.zip",
            196141, "6917f755793d40b8dd31068752b81548450f9b28db53e9ab3fb3151f7e1e49e1");
    private static readonly ReforgedFile Dxvk =
        new("dxvk", "DXVK x86",
            "https://github.com/Raz0r1337/DXVK/releases/download/v3.2/DXVK-WoW-x86.zip",
            3460824, "881127c273429b478160e432b0f8150697f15421483380f7c3a5e13061c14a9d");
    private static readonly ReforgedFile LuxVelum =
        new("luxvelum", "LuxVelum",
            "https://github.com/Stormhand-dev/Luxvelum/releases/download/v1.4.0/Luxvelum-Win32.zip",
            6190374, "b7c8ca10838f30508e5fcdfeda8a37b77e79cf72871c5c40708609545f3fecb7");
    private static readonly ReforgedFile LexaraFont =
        new("lexara-font", "Lexara HD Font",
            "https://github.com/Stormhand-dev/Lexara---HD-Font-Renderer-for-WoW-3.3.5/releases/download/1.0.3/dinput8.dll",
            783872, "adc146433bb333f9c7ab968c024a953147962a8672c91d3f0fe44049e2b7e450");
    private static readonly ReforgedFile LexaraSkia =
        new("lexara-skia", "Lexara Skia runtime",
            "https://github.com/Stormhand-dev/Lexara---HD-Font-Renderer-for-WoW-3.3.5/releases/download/1.0.3/skia.dll",
            2833920, "ef23addd3f27c748f5ef07608da2c71c3551454debdcb8d4d40141b6e9a057d4");
    private static readonly ReforgedFile LightShaders =
        new("light-shaders", "Additional light shaders",
            "https://github.com/Raz0r1337/WoW-lights-patch-shader/releases/download/v1.0.0/patch-5.MPQ.zip",
            158452, "6be3ca0eed6a47f5240c59760a997eeb6e724c58e509723b7b52fc559659f5ca");

    public ProjectReforgedInstallerService(HttpClient? http = null) =>
        _http = http ?? new HttpClient { Timeout = Timeout.InfiniteTimeSpan };

    public bool IsInstalled(string clientDirectory)
    {
        try
        {
            var state = LoadState(clientDirectory);
            return state is not null && state.Version == Version &&
                ReconcileWowPatchState(clientDirectory) &&
                MpqFiles.All(file =>
                {
                    var path = Path.Combine(clientDirectory, "Data", file.FileName);
                    return File.Exists(path) && new FileInfo(path).Length == file.Bytes;
                }) &&
                state.Files.All(relative => File.Exists(ManagedPath.Resolve(clientDirectory, relative))) &&
                state.Directories.All(relative => Directory.Exists(ManagedPath.Resolve(clientDirectory, relative)));
        }
        catch
        {
            return false;
        }
    }

    public async Task InstallAsync(
        string clientDirectory,
        IProgress<EnhancementProgress>? progress = null,
        CancellationToken cancellationToken = default)
    {
        var root = Path.GetFullPath(clientDirectory);
        if (!Directory.Exists(root))
            throw new DirectoryNotFoundException("The selected WoW client folder is missing.");
        var data = Path.Combine(root, "Data");
        if (!Directory.Exists(data))
            throw new DirectoryNotFoundException("The selected WoW client has no Data folder.");

        var work = Path.Combine(root, ".portalkeeper", "project-reforged");
        Directory.CreateDirectory(work);
        if (IsInstalled(root))
        {
            progress?.Report(new(100, "Project Reforged is installed."));
            return;
        }
        var state = LoadState(root) ?? new ReforgedState { Version = Version };
        var missingFiles = new List<ReforgedFile>();
        foreach (var file in MpqFiles)
        {
            if (!await FileMatchesAsync(
                    Path.Combine(data, file.FileName),
                    file.Sha256,
                    cancellationToken))
                missingFiles.Add(file);
        }
        var missingBytes = missingFiles.Sum(file => file.Bytes);
        var backupBytes = missingFiles
            .Select(file => Path.Combine(data, file.FileName))
            .Where(File.Exists)
            .Sum(path => new FileInfo(path).Length);
        var requiredBytes = missingBytes + backupBytes + 512L * 1024 * 1024;
        var drive = new DriveInfo(data);
        if (drive.AvailableFreeSpace < requiredBytes)
            throw new InvalidOperationException(
                $"Project Reforged needs at least {FormatBytes(requiredBytes)} free while installing.");

        var completed = 0L;
        var total = Math.Max(1, missingBytes);
        foreach (var file in MpqFiles)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var destination = ManagedPath.Resolve(root, $"Data/{file.FileName}");
            if (FileMatches(destination, file.Sha256))
            {
                completed += file.Bytes;
                continue;
            }

            ManagedRuntimeWriteGuard.Check(root, destination);
            BackupManagedTarget(root, state, destination);
            progress?.Report(new(
                completed * 90d / total,
                $"Installing Project Reforged {file.Label} ({file.Id})..."));
            await DownloadVerifiedFileAsync(
                $"{PatchBase}/{file.FileName}",
                destination,
                file.Bytes,
                file.Sha256,
                bytes =>
                {
                    var percent = Math.Min(90, (completed + bytes) * 90d / total);
                    progress?.Report(new(percent,
                        $"{file.Label}: {FormatBytes(bytes)} / {FormatBytes(file.Bytes)}"));
                },
                cancellationToken);
            completed += file.Bytes;
            AddManagedFile(state, root, destination, file.Sha256);
            SaveState(root, state);
        }

        await InstallDxvkAsync(root, state, progress, cancellationToken);
        await InstallLuxVelumAsync(root, state, progress, cancellationToken);
        await InstallLexaraAsync(root, state, progress, cancellationToken);
        await InstallLightShadersAsync(root, state, progress, cancellationToken);
        await InstallAndRunPatcherAsync(root, state, progress, cancellationToken);

        state.Version = Version;
        state.InstalledAtUtc = DateTimeOffset.UtcNow;
        SaveState(root, state);
        progress?.Report(new(100, "Project Reforged installed."));
    }

    public async Task RemoveAsync(
        string clientDirectory,
        IProgress<EnhancementProgress>? progress = null,
        CancellationToken cancellationToken = default)
    {
        var root = Path.GetFullPath(clientDirectory);
        var state = LoadState(root);
        if (state is null)
            return;

        var patcherScript = Path.Combine(
            root, ".portalkeeper", "project-reforged", "patcher",
            "St0nys-AIO-WoW-EXE-Patcher", "apply_patches.ps1");
        if (ReconcileWowPatchState(root))
        {
            if (state.WowPatchMode == BuiltInGlueXmlWowPatchMode)
            {
                progress?.Report(new(10, "Restoring the original Wow.exe GlueXML checks..."));
                RestoreGlueXmlPatch(root);
            }
            else
            {
                if (!File.Exists(patcherScript))
                    throw new InvalidOperationException(
                        "Project Reforged cannot restore Wow.exe because its patcher state is missing. No managed files were removed.");
                progress?.Report(new(10, "Restoring the original Wow.exe..."));
                await RunPatcherAsync(root, patcherScript, "none", cancellationToken);
            }
        }

        var backup = Path.Combine(
            root, ".portalkeeper", "backups", "project-reforged",
            "removed-" + DateTime.UtcNow.ToString("yyyyMMdd-HHmmss"));
        var originals = Path.Combine(
            root, ".portalkeeper", "backups", "project-reforged", "originals");
        foreach (var relative in state.Files)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var path = ManagedPath.Resolve(root, relative);
            if (File.Exists(path))
            {
                var backupPath = Path.Combine(backup, relative);
                Directory.CreateDirectory(Path.GetDirectoryName(backupPath)!);
                File.Move(path, backupPath, true);
            }

            var original = Path.Combine(originals, relative);
            if (File.Exists(original))
            {
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                File.Copy(original, path, false);
            }
        }
        foreach (var relative in state.Directories)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var path = ManagedPath.Resolve(root, relative);
            var backupPath = Path.Combine(backup, relative);
            if (Directory.Exists(path))
            {
                Directory.CreateDirectory(Path.GetDirectoryName(backupPath)!);
                Directory.Move(path, backupPath);
            }
            else if (File.Exists(path))
            {
                Directory.CreateDirectory(Path.GetDirectoryName(backupPath)!);
                File.Move(path, backupPath, true);
            }

            var original = Path.Combine(originals, relative);
            if (Directory.Exists(original))
                Directory.Move(original, path);
            else if (File.Exists(original))
            {
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                File.Copy(original, path, false);
            }
        }

        TryDeleteDirectory(Path.Combine(root, ".portalkeeper", "project-reforged"));
        progress?.Report(new(100, "Project Reforged removed; backups retained."));
    }

    private async Task InstallDxvkAsync(
        string root,
        ReforgedState state,
        IProgress<EnhancementProgress>? progress,
        CancellationToken cancellationToken)
    {
        progress?.Report(new(91, "Installing DXVK x86..."));
        var archive = await DownloadDependencyAsync(Dxvk, cancellationToken);
        var output = Path.Combine(root, "d3d9.dll");
        ManagedRuntimeWriteGuard.Check(root, output);
        BackupManagedTarget(root, state, output);
        ExtractEntry(archive, "d3d9.dll", output);
        VerifyExtractedFile(output,
            "f82d4e8f48ecf0d23c4bb2b989cdd1f5136476f596b21ed43e146f9a92be9b9b");
        AddManagedFile(state, root, output,
            "f82d4e8f48ecf0d23c4bb2b989cdd1f5136476f596b21ed43e146f9a92be9b9b");
        SaveState(root, state);
    }

    private async Task InstallLuxVelumAsync(
        string root,
        ReforgedState state,
        IProgress<EnhancementProgress>? progress,
        CancellationToken cancellationToken)
    {
        progress?.Report(new(93, "Installing LuxVelum..."));
        var archive = await DownloadDependencyAsync(LuxVelum, cancellationToken);
        var luxDataDirectory = ManagedPath.Resolve(root, "Data/Luxvelum");
        ManagedRuntimeWriteGuard.Check(root, luxDataDirectory);
        if (Directory.Exists(luxDataDirectory) &&
            !state.Directories.Contains("Data/Luxvelum", StringComparer.OrdinalIgnoreCase))
            BackupDirectory(root, luxDataDirectory, state);
        var entries = new[]
        {
            ("Luxvelum.dll", "1224af0de3bbf50e7b81574e428f12c34258f993e64b91cb0b0de51e91039173"),
            ("Data/Luxvelum/fogdata.bin", "d928093c005597e76c6d9f3119ed0b31c56a96f86c4ae2825910e8ad3fa71a15"),
            ("Data/Luxvelum/fogdata-without-darker-nights.bin", "89a22608aaabf7bff2db60352b07923d409ac213c08fcc9ac4e80164f204eb83"),
            ("Data/Luxvelum/waterdata.bin", "6e09ad128d0d73c94231e76b4491a8bbac1a27fad9c1aaa54c846f04ad72d99c"),
            ("Data/Luxvelum/zones.ini", "63c8713a9cae3363f5f94ba4ee8f64f06dba5b722512755118000c9fd601588f"),
            ("WTF/Luxvelum.ini", "76d1f245d614e8e8281e492babb3a9ad3471f688718d6210d86a69450f51239e")
        };
        foreach (var (relative, hash) in entries)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var output = ManagedPath.Resolve(root, relative);
            ManagedRuntimeWriteGuard.Check(root, output);
            BackupManagedTarget(root, state, output);
            ExtractEntry(archive, relative, output);
            VerifyExtractedFile(output, hash);
            AddManagedFile(state, root, output, hash);
        }
        if (!state.Directories.Contains("Data/Luxvelum", StringComparer.OrdinalIgnoreCase))
            state.Directories.Add("Data/Luxvelum");
        SaveState(root, state);
    }

    private async Task InstallLexaraAsync(
        string root,
        ReforgedState state,
        IProgress<EnhancementProgress>? progress,
        CancellationToken cancellationToken)
    {
        progress?.Report(new(95, "Installing Lexara HD fonts..."));
        var dinput = Path.Combine(root, "dinput8.dll");
        ManagedRuntimeWriteGuard.Check(root, dinput);
        BackupManagedTarget(root, state, dinput);
        await DownloadVerifiedFileAsync(
            LexaraFont.Url, dinput, LexaraFont.Bytes, LexaraFont.Sha256, null, cancellationToken);
        AddManagedFile(state, root, dinput, LexaraFont.Sha256);

        var skia = Path.Combine(root, "skia.dll");
        ManagedRuntimeWriteGuard.Check(root, skia);
        BackupManagedTarget(root, state, skia);
        await DownloadVerifiedFileAsync(
            LexaraSkia.Url, skia, LexaraSkia.Bytes, LexaraSkia.Sha256, null, cancellationToken);
        AddManagedFile(state, root, skia, LexaraSkia.Sha256);
        SaveState(root, state);
    }

    private async Task InstallLightShadersAsync(
        string root,
        ReforgedState state,
        IProgress<EnhancementProgress>? progress,
        CancellationToken cancellationToken)
    {
        progress?.Report(new(97, "Installing extended-light shaders..."));
        var archive = await DownloadDependencyAsync(LightShaders, cancellationToken);
        var data = ManagedPath.Resolve(root, "Data");
        var destination = ManagedPath.Resolve(root, "Data/patch-5.MPQ");
        ManagedRuntimeWriteGuard.Check(root, destination);
        if (File.Exists(destination))
        {
            BackupManagedTarget(root, state, destination);
            File.Delete(destination);
        }
        else if (Directory.Exists(destination) &&
                 !state.Directories.Contains("Data/patch-5.MPQ", StringComparer.OrdinalIgnoreCase))
        {
            BackupDirectory(root, destination, state);
        }
        ExtractArchive(archive, data);
        if (!Directory.Exists(destination))
            throw new InvalidDataException("The extended-light shader archive did not contain patch-5.MPQ.");
        if (!state.Directories.Contains("Data/patch-5.MPQ", StringComparer.OrdinalIgnoreCase))
            state.Directories.Add("Data/patch-5.MPQ");
        SaveState(root, state);
    }

    private async Task InstallAndRunPatcherAsync(
        string root,
        ReforgedState state,
        IProgress<EnhancementProgress>? progress,
        CancellationToken cancellationToken)
    {
        progress?.Report(new(98, "Preparing Project Reforged executable patches..."));
        var archive = await DownloadDependencyAsync(Patcher, cancellationToken);
        var patcherRoot = Path.Combine(root, ".portalkeeper", "project-reforged", "patcher");
        ExtractArchive(archive, patcherRoot);
        var script = Directory
            .EnumerateFiles(patcherRoot, "apply_patches.ps1", SearchOption.AllDirectories)
            .FirstOrDefault()
            ?? throw new InvalidDataException("The Project Reforged patcher archive is invalid.");

        var powerShell = PowerShellPath();
        if (powerShell is not null)
        {
            progress?.Report(new(99, "Applying the official Project Reforged executable preset..."));
            await RunPatcherAsync(root, script, "reforged", cancellationToken, powerShell);
            state.WowPatchMode = OfficialWowPatchMode;
        }

        if (!IsWowExecutablePatched(root))
        {
            progress?.Report(new(
                99,
                powerShell is null
                    ? "PowerShell 7 was not found. Applying the verified GlueXML compatibility patch..."
                    : "The Windows PowerShell helper did not modify Wow.exe. Applying the verified GlueXML compatibility patch..."));
            ApplyGlueXmlPatch(root, Path.Combine(
                root, ".portalkeeper", "project-reforged", "patcher.log"));
            state.WowPatchMode = BuiltInGlueXmlWowPatchMode;
        }

        if (!IsWowExecutablePatched(root))
            throw new InvalidDataException(
                "Wow.exe still does not contain the required custom GlueXML mutations after patching. See patcher.log.");

        state.WowPatched = true;
        SaveState(root, state);
    }

    internal bool ReconcileWowPatchState(string clientDirectory)
    {
        var root = Path.GetFullPath(clientDirectory);
        var state = LoadState(root);
        if (state is null)
            return false;

        var executableIsPatched = IsWowExecutablePatched(root);
        if (state.WowPatched && !executableIsPatched)
        {
            state.WowPatched = false;
            SaveState(root, state);
        }
        return state.WowPatched && executableIsPatched;
    }

    internal static bool IsWowExecutablePatched(string clientDirectory)
    {
        var executable = ClientService.FindWowExecutable(clientDirectory);
        if (executable is null)
            return false;

        try
        {
            using var stream = File.OpenRead(executable);
            Span<byte> actual = stackalloc byte[RequiredWowPatchBytes.Max(entry => entry.Patched.Length)];
            foreach (var (offset, _, expected) in RequiredWowPatchBytes)
            {
                if (stream.Length < offset + expected.Length)
                    return false;
                stream.Position = offset;
                stream.ReadExactly(actual[..expected.Length]);
                if (!actual[..expected.Length].SequenceEqual(expected))
                    return false;
            }
            return true;
        }
        catch
        {
            return false;
        }
    }

    private async Task RunPatcherAsync(
        string root,
        string script,
        string selection,
        CancellationToken cancellationToken,
        string? executable = null)
    {
        executable ??= PowerShellPath()
            ?? throw new InvalidOperationException(
                "PowerShell is required for the Project Reforged Wow.exe patches.");
        var wow = ClientService.FindWowExecutable(root)
            ?? throw new FileNotFoundException("Wow.exe was not found.");
        var logPath = Path.Combine(root, ".portalkeeper", "project-reforged", "patcher.log");
        Directory.CreateDirectory(Path.GetDirectoryName(logPath)!);

        var startInfo = new ProcessStartInfo
        {
            FileName = executable,
            WorkingDirectory = Path.GetDirectoryName(script)!,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true
        };
        foreach (var argument in new[]
                 {
                     "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script,
                     "-Language", "en", "-Select", selection, "-Unattended",
                     "-Path", wow
                 })
            startInfo.ArgumentList.Add(argument);

        using var process = Process.Start(startInfo)
            ?? throw new InvalidOperationException("The Project Reforged patcher did not start.");
        var outputTask = process.StandardOutput.ReadToEndAsync(cancellationToken);
        var errorTask = process.StandardError.ReadToEndAsync(cancellationToken);
        await process.WaitForExitAsync(cancellationToken);
        var output = await outputTask;
        var error = await errorTask;
        await File.WriteAllTextAsync(logPath, output + Environment.NewLine + error, cancellationToken);
        if (process.ExitCode != 0)
            throw new InvalidOperationException(
                $"Project Reforged executable patching failed with exit code {process.ExitCode}. See {logPath}.");
    }

    internal static void ApplyGlueXmlPatch(string clientDirectory, string? logPath = null) =>
        SetGlueXmlPatch(clientDirectory, apply: true, logPath);

    internal static void RestoreGlueXmlPatch(string clientDirectory) =>
        SetGlueXmlPatch(clientDirectory, apply: false, logPath: null);

    private static void SetGlueXmlPatch(string clientDirectory, bool apply, string? logPath)
    {
        var executable = ClientService.FindWowExecutable(clientDirectory)
            ?? throw new FileNotFoundException("Wow.exe was not found.");

        using var stream = new FileStream(
            executable, FileMode.Open, FileAccess.ReadWrite, FileShare.Read);
        Span<byte> actual = stackalloc byte[RequiredWowPatchBytes.Max(entry => entry.Patched.Length)];
        var changes = new List<(int Offset, byte[] Bytes)>();
        foreach (var (offset, original, patched) in RequiredWowPatchBytes)
        {
            var source = apply ? patched : original;
            var other = apply ? original : patched;
            if (stream.Length < offset + source.Length)
                throw new InvalidDataException(
                    $"Wow.exe is too small to contain the Project Reforged patch at 0x{offset:X}.");
            stream.Position = offset;
            stream.ReadExactly(actual[..source.Length]);
            var current = actual[..source.Length];
            if (current.SequenceEqual(source))
                continue;
            if (!current.SequenceEqual(other))
                throw new InvalidDataException(
                    $"Wow.exe contains unexpected bytes at 0x{offset:X}; refusing to patch it.");

            changes.Add((offset, source));
        }

        foreach (var (offset, bytes) in changes)
        {
            stream.Position = offset;
            stream.Write(bytes);
        }
        if (changes.Count > 0)
            stream.Flush(flushToDisk: true);

        if (!apply)
            return;
        if (!IsWowExecutablePatched(clientDirectory))
            throw new InvalidDataException(
                "The built-in GlueXML patch did not produce the required executable mutations.");
        if (logPath is null)
            return;

        Directory.CreateDirectory(Path.GetDirectoryName(logPath)!);
        File.AppendAllText(
            logPath,
            "The official PowerShell patcher was unavailable or did not modify Wow.exe; " +
            "the launcher applied St0ny patch 19's six verified GlueXML mutations." +
            Environment.NewLine);
    }

    private async Task<string> DownloadDependencyAsync(
        ReforgedFile file,
        CancellationToken cancellationToken)
    {
        var cache = Path.Combine(Path.GetTempPath(), "AniWoW-Launcher", "project-reforged", file.Id);
        Directory.CreateDirectory(cache);
        var path = Path.Combine(cache, Path.GetFileName(new Uri(file.Url).LocalPath));
        await DownloadVerifiedFileAsync(
            file.Url, path, file.Bytes, file.Sha256, null, cancellationToken);
        return path;
    }

    private async Task DownloadVerifiedFileAsync(
        string url,
        string destination,
        long expectedBytes,
        string expectedSha256,
        Action<long>? progress,
        CancellationToken cancellationToken)
    {
        if (await FileMatchesAsync(destination, expectedSha256, cancellationToken))
            return;

        Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
        var partial = destination + ".aniwow.part";
        var existing = File.Exists(partial) ? new FileInfo(partial).Length : 0;
        if (existing > expectedBytes)
        {
            File.Delete(partial);
            existing = 0;
        }

        using var request = new HttpRequestMessage(HttpMethod.Get, url);
        if (existing > 0)
            request.Headers.Range = new RangeHeaderValue(existing, null);
        using var response = await _http.SendAsync(
            request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
        if (response.StatusCode == HttpStatusCode.RequestedRangeNotSatisfiable && existing == expectedBytes)
        {
            // The partial already has the expected size; validation below decides.
        }
        else
        {
            response.EnsureSuccessStatusCode();
            var append = existing > 0 && response.StatusCode == HttpStatusCode.PartialContent;
            if (!append)
                existing = 0;
            await using var remote = await response.Content.ReadAsStreamAsync(cancellationToken);
            await using var local = new FileStream(
                partial, append ? FileMode.Append : FileMode.Create, FileAccess.Write,
                FileShare.None, 1024 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan);
            var buffer = new byte[1024 * 1024];
            long downloaded = existing;
            while (true)
            {
                var read = await remote.ReadAsync(buffer.AsMemory(), cancellationToken);
                if (read == 0)
                    break;
                await local.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
                downloaded += read;
                progress?.Invoke(downloaded);
            }
            await local.FlushAsync(cancellationToken);
        }

        if (new FileInfo(partial).Length != expectedBytes)
            throw new InvalidDataException(
                $"Downloaded size mismatch for {Path.GetFileName(destination)}.");
        if (!await FileMatchesAsync(partial, expectedSha256, cancellationToken))
        {
            File.Delete(partial);
            throw new InvalidDataException(
                $"SHA-256 verification failed for {Path.GetFileName(destination)}.");
        }
        File.Move(partial, destination, true);
    }

    private static void ExtractEntry(string archivePath, string entryName, string destination)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
        using var archive = ZipFile.OpenRead(archivePath);
        var entry = archive.GetEntry(entryName)
            ?? throw new InvalidDataException($"Archive entry missing: {entryName}");
        var temp = destination + ".aniwow.tmp";
        entry.ExtractToFile(temp, true);
        File.Move(temp, destination, true);
    }

    private static void ExtractArchive(string archivePath, string destination)
    {
        var root = Path.GetFullPath(destination) + Path.DirectorySeparatorChar;
        Directory.CreateDirectory(destination);
        using var archive = ZipFile.OpenRead(archivePath);
        foreach (var entry in archive.Entries)
        {
            var target = Path.GetFullPath(Path.Combine(destination, entry.FullName));
            if (!target.StartsWith(root, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("The Project Reforged update contains an unsafe path.");
            if (string.IsNullOrEmpty(entry.Name))
            {
                Directory.CreateDirectory(target);
                continue;
            }
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            entry.ExtractToFile(target, true);
        }
    }

    private static void BackupManagedTarget(string root, ReforgedState state, string path)
    {
        var relative = Path.GetRelativePath(root, path).Replace('\\', '/');
        if (!File.Exists(path) || state.Files.Contains(relative, StringComparer.OrdinalIgnoreCase))
            return;
        var backup = Path.Combine(
            root, ".portalkeeper", "backups", "project-reforged", "originals", relative);
        Directory.CreateDirectory(Path.GetDirectoryName(backup)!);
        if (!File.Exists(backup))
            File.Copy(path, backup, false);
    }

    private static void BackupDirectory(string root, string path, ReforgedState state)
    {
        var relative = Path.GetRelativePath(root, path).Replace('\\', '/');
        if (state.Directories.Contains(relative, StringComparer.OrdinalIgnoreCase))
            return;
        var backup = Path.Combine(
            root, ".portalkeeper", "backups", "project-reforged", "originals", relative);
        Directory.CreateDirectory(Path.GetDirectoryName(backup)!);
        if (!Directory.Exists(backup))
            CopyDirectory(path, backup);
    }

    private static void AddManagedFile(ReforgedState state, string root, string path, string hash)
    {
        var relative = Path.GetRelativePath(root, path).Replace('\\', '/');
        state.Files.RemoveAll(value => value.Equals(relative, StringComparison.OrdinalIgnoreCase));
        state.Files.Add(relative);
        state.FileHashes[relative] = hash.ToLowerInvariant();
    }

    private static bool FileMatches(string path, string expectedSha256)
    {
        if (!File.Exists(path) || expectedSha256.Length != 64)
            return false;
        using var stream = File.OpenRead(path);
        return Convert.ToHexString(SHA256.HashData(stream))
            .Equals(expectedSha256, StringComparison.OrdinalIgnoreCase);
    }

    private static Task<bool> FileMatchesAsync(
        string path,
        string expectedSha256,
        CancellationToken cancellationToken) =>
        Task.Run(() => FileMatches(path, expectedSha256), cancellationToken);

    private static string StatePath(string root) =>
        Path.Combine(root, ".portalkeeper", "project-reforged", "state.json");

    private static ReforgedState? LoadState(string root)
    {
        var path = StatePath(root);
        if (!File.Exists(path))
            return null;
        try { return JsonSerializer.Deserialize<ReforgedState>(File.ReadAllText(path)); }
        catch { return null; }
    }

    private static void SaveState(string root, ReforgedState state)
    {
        var path = StatePath(root);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var temp = path + ".tmp";
        File.WriteAllText(temp, JsonSerializer.Serialize(state, new JsonSerializerOptions { WriteIndented = true }));
        File.Move(temp, path, true);
    }

    private static string? PowerShellPath()
    {
        var names = OperatingSystem.IsWindows()
            ? new[] { "pwsh.exe", "powershell.exe" }
            : new[] { "pwsh", "powershell" };
        foreach (var name in names)
        {
            foreach (var directory in (Environment.GetEnvironmentVariable("PATH") ?? "")
                         .Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries))
            {
                var candidate = Path.Combine(directory.Trim('"'), name);
                if (File.Exists(candidate))
                    return candidate;
            }
        }
        return null;
    }

    private static void VerifyExtractedFile(string path, string expectedSha256)
    {
        if (!FileMatches(path, expectedSha256))
            throw new InvalidDataException(
                $"Extracted dependency failed SHA-256 verification: {Path.GetFileName(path)}");
    }

    private static void TryDeleteDirectory(string path)
    {
        try { if (Directory.Exists(path)) Directory.Delete(path, true); }
        catch { }
    }

    private static string FormatBytes(long bytes)
    {
        string[] units = { "B", "KB", "MB", "GB", "TB" };
        var value = (double)bytes;
        var unit = 0;
        while (value >= 1024 && unit < units.Length - 1) { value /= 1024; unit++; }
        return $"{value:0.#} {units[unit]}";
    }

    private static void CopyDirectory(string source, string destination)
    {
        Directory.CreateDirectory(destination);
        foreach (var directory in Directory.EnumerateDirectories(source, "*", SearchOption.AllDirectories))
            Directory.CreateDirectory(Path.Combine(destination, Path.GetRelativePath(source, directory)));
        foreach (var file in Directory.EnumerateFiles(source, "*", SearchOption.AllDirectories))
            File.Copy(file, Path.Combine(destination, Path.GetRelativePath(source, file)), true);
    }

    private sealed record ReforgedFile(
        string Id,
        string Label,
        string FileName,
        long Bytes,
        string Sha256)
    {
        public string Url => FileName;
    }

    private sealed class ReforgedState
    {
        public string Version { get; set; } = "";
        public DateTimeOffset? InstalledAtUtc { get; set; }
        public bool WowPatched { get; set; }
        public string WowPatchMode { get; set; } = "";
        public List<string> Files { get; set; } = new();
        public Dictionary<string, string> FileHashes { get; set; } = new(StringComparer.OrdinalIgnoreCase);
        public List<string> Directories { get; set; } = new();
    }
}
