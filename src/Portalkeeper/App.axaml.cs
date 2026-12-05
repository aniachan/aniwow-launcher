using Avalonia;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Markup.Xaml;
using Portalkeeper.ViewModels;
using Portalkeeper.Views;

namespace Portalkeeper;

public partial class App : Application
{
    public override void Initialize()
    {
        AvaloniaXamlLoader.Load(this);
    }

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
        {
            var updateWindow = new UpdateWindow();
            desktop.MainWindow = updateWindow;
            updateWindow.ContinueToLauncher += (_, _) =>
            {
                var mainWindow = new MainWindow
                {
                    DataContext = new MainViewModel()
                };
                desktop.MainWindow = mainWindow;
                mainWindow.Show();
                updateWindow.Close();
            };
        }

        base.OnFrameworkInitializationCompleted();
    }
}
