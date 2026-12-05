using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Portalkeeper.Services;

public sealed record LoginCredentials(string Username, string Password);

/// <summary>
/// Uses DPAPI on Windows and the OS keyring on Linux. The password is never
/// written into launcher settings and never included in status/error text.
/// </summary>
public sealed class CredentialStore
{
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("AniWoW-Launcher-v1");
    private readonly string _credentialPath;

    public CredentialStore(string? credentialPath = null)
    {
        var applicationData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        _credentialPath = credentialPath ?? Path.Combine(
            applicationData,
            "AniWoW Launcher",
            "credentials.dat");
    }

    public bool SupportsSecurePersistence =>
        OperatingSystem.IsWindows() || FindOnPath("secret-tool") is not null;

    public LoginCredentials? TryLoad(string username)
    {
        if (string.IsNullOrWhiteSpace(username) || !SupportsSecurePersistence)
            return null;

        try
        {
            var password = OperatingSystem.IsWindows()
                ? LoadWindows(username)
                : LoadLinux(username);
            return string.IsNullOrWhiteSpace(password)
                ? null
                : new LoginCredentials(username, password);
        }
        catch
        {
            return null;
        }
    }

    public bool Save(LoginCredentials credentials)
    {
        if (!SupportsSecurePersistence ||
            string.IsNullOrWhiteSpace(credentials.Username) ||
            string.IsNullOrEmpty(credentials.Password))
            return false;

        try
        {
            if (OperatingSystem.IsWindows())
                SaveWindows(credentials);
            else
                SaveLinux(credentials);
            return true;
        }
        catch
        {
            return false;
        }
    }

    public void Clear(string? username)
    {
        try
        {
            if (OperatingSystem.IsWindows())
            {
                if (File.Exists(_credentialPath))
                    File.Delete(_credentialPath);
            }
            else if (!string.IsNullOrWhiteSpace(username) &&
                     FindOnPath("secret-tool") is { } secretTool)
            {
                Run(secretTool,
                    "clear", "launcher", "aniwow", "account", username,
                    null);
            }
        }
        catch
        {
            // Clearing an unavailable credential is already the desired result.
        }
    }

    [SupportedOSPlatform("windows")]
    private void SaveWindows(LoginCredentials credentials)
    {
        var directory = Path.GetDirectoryName(_credentialPath)
            ?? throw new InvalidOperationException("Credential directory is unavailable.");
        Directory.CreateDirectory(directory);

        var plaintext = JsonSerializer.SerializeToUtf8Bytes(credentials);
        try
        {
            var protectedBytes = ProtectedData.Protect(
                plaintext,
                Entropy,
                DataProtectionScope.CurrentUser);
            var temporary = _credentialPath + ".tmp";
            File.WriteAllBytes(temporary, protectedBytes);
            File.Move(temporary, _credentialPath, true);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(plaintext);
        }
    }

    [SupportedOSPlatform("windows")]
    private string? LoadWindows(string username)
    {
        if (!File.Exists(_credentialPath))
            return null;

        var protectedBytes = File.ReadAllBytes(_credentialPath);
        var plaintext = ProtectedData.Unprotect(
            protectedBytes,
            Entropy,
            DataProtectionScope.CurrentUser);
        try
        {
            var credentials = JsonSerializer.Deserialize<LoginCredentials>(plaintext);
            return credentials?.Username.Equals(username, StringComparison.OrdinalIgnoreCase) == true
                ? credentials.Password
                : null;
        }
        finally
        {
            CryptographicOperations.ZeroMemory(plaintext);
        }
    }

    private static void SaveLinux(LoginCredentials credentials)
    {
        var secretTool = FindOnPath("secret-tool")
            ?? throw new InvalidOperationException("secret-tool is unavailable.");
        if (Run(secretTool,
                "store", "--label=AniWoW Launcher", "launcher", "aniwow", "account", credentials.Username,
                credentials.Password) is null)
            throw new InvalidOperationException("The Linux secret service rejected the credential.");
    }

    private static string? LoadLinux(string username)
    {
        var secretTool = FindOnPath("secret-tool");
        if (secretTool is null)
            return null;

        return Run(secretTool,
            "lookup", "launcher", "aniwow", "account", username,
            null)?.TrimEnd('\r', '\n');
    }

    private static string? Run(string executable, string first, string second,
        string third, string fourth, string fifth, string? sixth, string? stdin = null)
    {
        var startInfo = new ProcessStartInfo
        {
            FileName = executable,
            UseShellExecute = false,
            RedirectStandardInput = stdin is not null,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true
        };
        startInfo.ArgumentList.Add(first);
        startInfo.ArgumentList.Add(second);
        startInfo.ArgumentList.Add(third);
        startInfo.ArgumentList.Add(fourth);
        startInfo.ArgumentList.Add(fifth);
        if (sixth is not null)
            startInfo.ArgumentList.Add(sixth);

        using var process = Process.Start(startInfo)
            ?? throw new InvalidOperationException("The credential helper could not start.");
        if (stdin is not null)
            process.StandardInput.Write(stdin);
        process.StandardInput.Close();
        var output = process.StandardOutput.ReadToEnd();
        process.StandardError.ReadToEnd();
        process.WaitForExit();
        return process.ExitCode == 0 ? output : null;
    }

    private static string? FindOnPath(string executableName)
    {
        var path = Environment.GetEnvironmentVariable("PATH");
        if (string.IsNullOrWhiteSpace(path))
            return null;

        foreach (var directory in path.Split(Path.PathSeparator))
        {
            if (string.IsNullOrWhiteSpace(directory))
                continue;
            var candidate = Path.Combine(directory, executableName);
            if (File.Exists(candidate))
                return candidate;
        }

        return null;
    }
}
