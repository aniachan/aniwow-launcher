using System;
using System.Threading.Tasks;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Portalkeeper.Services;

namespace Portalkeeper.Views;

public partial class UpdateWindow : Window
{
    private bool _started;

    public event EventHandler? ContinueToLauncher;

    public UpdateWindow()
    {
        InitializeComponent();
        Opened += UpdateWindow_Opened;
    }

    private async void UpdateWindow_Opened(object? sender, EventArgs e)
    {
        if (_started)
            return;
        _started = true;

        var progress = new Progress<LauncherUpdateProgress>(update =>
        {
            StatusText.Text = update.Status;
            UpdateProgress.Value = update.Percent;
        });

        try
        {
            var updater = new LauncherUpdateService();
            var updateStarted = await updater.StartUpdaterIfAvailableAsync(
                RealmConfigurationService.CurrentVersion,
                AppContext.BaseDirectory,
                progress);
            if (updateStarted)
            {
                RemainingText.Text = "Applying update and restarting...";
                await Task.Delay(1000);
                (Application.Current?.ApplicationLifetime as
                    IClassicDesktopStyleApplicationLifetime)?.Shutdown();
                return;
            }
        }
        catch (Exception ex)
        {
            LauncherUpdateLog.Write("Automatic update failed", ex.Message);
            StatusText.Text = "Update check unavailable. Starting the current launcher...";
        }

        ContinueToLauncher?.Invoke(this, EventArgs.Empty);
    }
}
