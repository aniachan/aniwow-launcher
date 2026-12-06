import SwiftUI
import AppKit
import Foundation
import UniformTypeIdentifiers

@main
struct WoWSiliconSwiftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var viewModel = MainDashboardViewModel()

    var body: some Scene {
        Window("AniWoW", id: "main") {
            MainDashboardView(viewModel: viewModel, wineMigration: viewModel.wineMigration)
                .frame(minWidth: 850, minHeight: 500)
                .preferredColorScheme(.dark)
                .background(WindowConfigurator(
                    title: "AniWoW Launcher v\(appVersion)",
                    width: windowWidth,
                    height: windowHeight
                ))
                .registerEnvironmentValues(viewModel)
                .onAppear {
                    appDelegate.firstWindowDidAppear()
                    viewModel.startWineProfileMigrationIfNeeded()
                    configureApplication()
                }
        }
        .defaultSize(width: windowWidth, height: windowHeight)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unifiedCompact)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates...") {
                    UpdaterService.shared.checkForUpdates()
                }
            }
        }
    }

    private func configureApplication() {
        AniWowInstallLog.write("Launcher started", appVersion)
        if let image = turtleIconImage() {
            NSApplication.shared.applicationIconImage = image
        }
        _ = UpdaterService.shared
        UpdaterService.shared.checkForUpdatesOnLaunch()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appLaunchInterval: LaunchPerformanceInterval? = LaunchPerformance.beginAppLaunch()

    func firstWindowDidAppear() {
        guard let appLaunchInterval else { return }
        LaunchPerformance.endAppLaunch(appLaunchInterval)
        self.appLaunchInterval = nil
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        .terminateNow
    }
}

#Preview {
    MainDashboardView(
        viewModel: .preview,
        wineMigration: MainDashboardViewModel.preview.wineMigration
    )
        .fixedSize()
}
