using System;
using Avalonia;
using Portalkeeper.Services;

namespace Portalkeeper;

sealed class Program
{
    [STAThread]
    public static void Main(string[] args)
    {
        if (LauncherUpdater.IsUpdateInvocation(args))
        {
            Environment.ExitCode = LauncherUpdater.RunAsync(args).GetAwaiter().GetResult();
            return;
        }

        BuildAvaloniaApp().StartWithClassicDesktopLifetime(args);
    }

    public static AppBuilder BuildAvaloniaApp()
        => AppBuilder.Configure<App>()
            .UsePlatformDetect()
#if DEBUG
            .WithDeveloperTools()
#endif
            .WithInterFont()
            .LogToTrace();
}
