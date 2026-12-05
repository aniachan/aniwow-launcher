using Avalonia.Controls;
using Avalonia.Interactivity;
using Portalkeeper.ViewModels;

namespace Portalkeeper.Views;

public partial class ContentOptionsWindow : Window
{
    public ContentOptionsWindow()
    {
        InitializeComponent();
    }

    private async void Sync_Click(object? sender, RoutedEventArgs e)
    {
        if (DataContext is MainViewModel viewModel)
            await viewModel.ApplyContentOptionsAsync();
    }

    private void Close_Click(object? sender, RoutedEventArgs e) => Close();
}
