using System;
using System.IO;
using System.Linq;

namespace Portalkeeper.Services;

public static class LauncherUpdateLog
{
    private static readonly object Sync = new();

    private static string LogPath
    {
        get
        {
            var directory = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "AniWoW Launcher");
            Directory.CreateDirectory(directory);
            return Path.Combine(directory, "launcher-update.log");
        }
    }

    public static string LastMessage
    {
        get
        {
            try
            {
                var path = LogPath;
                if (!File.Exists(path))
                    return "No launcher update attempt has been recorded.";
                var line = File.ReadLines(path).LastOrDefault();
                return string.IsNullOrWhiteSpace(line)
                    ? "No launcher update attempt has been recorded."
                    : line;
            }
            catch
            {
                return "Launcher update status is unavailable.";
            }
        }
    }

    public static void Write(string stage, string? detail = null)
    {
        try
        {
            lock (Sync)
            {
                var path = LogPath;
                var message = $"{DateTime.UtcNow:yyyy-MM-ddTHH:mm:ssZ} {stage}" +
                    (string.IsNullOrWhiteSpace(detail) ? "" : $": {detail}");
                File.AppendAllText(path, message + Environment.NewLine);
                if (new FileInfo(path).Length > 256 * 1024)
                {
                    var lines = File.ReadLines(path).TakeLast(500).ToArray();
                    File.WriteAllLines(path, lines);
                }
            }
        }
        catch
        {
            // Diagnostics must never block launcher startup.
        }
    }
}
