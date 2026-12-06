import AppKit
import SwiftUI
import XCTest
@testable import WoWSiliconSwift

@MainActor
final class AniWowLayoutSnapshotTests: XCTestCase {
    func testMainDashboardRendersAtDefaultSize() throws {
        try render(width: windowWidth, height: windowHeight, name: "aniwow-main-default")
    }

    func testMainDashboardRendersAtMinimumSize() throws {
        try render(width: 850, height: 500, name: "aniwow-main-minimum")
    }

    func testLoginPageRendersInsideLauncher() throws {
        try render(width: windowWidth, height: windowHeight, name: "aniwow-login", page: .login)
    }

    func testExtrasPageRendersInsideLauncher() throws {
        try render(width: 850, height: 500, name: "aniwow-extras", page: .extras)
    }

    func testFixedWindowFitsFourteenInchMacBookVisibleArea() {
        let size = WindowConfigurator.clampedContentSize(
            width: windowWidth,
            height: windowHeight,
            visibleFrame: NSRect(x: 0, y: 0, width: 1512, height: 900)
        )

        XCTAssertEqual(size.width, windowWidth)
        XCTAssertEqual(size.height, windowHeight)
    }

    func testMainDashboardInsideRealMacWindow() throws {
        _ = NSApplication.shared
        let viewModel = MainDashboardViewModel.preview
        let root = MainDashboardView(
            viewModel: viewModel,
            wineMigration: viewModel.wineMigration
        )
        .environment(\.colorScheme, .dark)

        let hostingView = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: windowWidth, height: windowHeight),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.setContentSize(NSSize(width: windowWidth, height: windowHeight))
        window.orderFrontRegardless()
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        XCTAssertEqual(hostingView.bounds.width, windowWidth, accuracy: 1)
        XCTAssertEqual(hostingView.bounds.height, windowHeight, accuracy: 1)
        XCTAssertFalse(window.styleMask.contains(.resizable))

        let bounds = hostingView.bounds
        let bitmap = try XCTUnwrap(hostingView.bitmapImageRepForCachingDisplay(in: bounds))
        hostingView.cacheDisplay(in: bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let basePath = ProcessInfo.processInfo.environment["ANIWOW_UI_SNAPSHOT"]
            ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("aniwow-main.png").path
        let output = URL(fileURLWithPath: basePath)
            .deletingLastPathComponent()
            .appendingPathComponent("aniwow-real-window.png")
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: output, options: .atomic)
        window.close()
    }

    private func render(width: CGFloat, height: CGFloat, name: String, page: LauncherPage = .games) throws {
        let viewModel = MainDashboardViewModel.preview
        let content = ClassicLauncherView(
            viewModel: viewModel,
            wineMigration: viewModel.wineMigration,
            onOptions: {}, onTroubleshooting: {}, onAddons: {}, onMods: {},
            initialPage: page
        )
        .background { DashboardBackgroundView() }
        .tint(Color(red: 0.0, green: 0.62, blue: 0.84))
        .frame(width: width, height: height)
        .environment(\.colorScheme, .dark)

        // ScrollView and native progress controls require an AppKit host;
        // ImageRenderer silently omits them from the snapshot.
        _ = NSApplication.shared
        let host = NSHostingView(rootView: content)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(host.bounds.width, width, accuracy: 1)
        XCTAssertEqual(host.bounds.height, height, accuracy: 1)
        let representation = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: representation)
        let data = try XCTUnwrap(representation.representation(using: .png, properties: [:]))
        defer { window.close() }
        let basePath = ProcessInfo.processInfo.environment["ANIWOW_UI_SNAPSHOT"]
            ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("\(name).png").path
        let baseURL = URL(fileURLWithPath: basePath)
        let output = baseURL.deletingLastPathComponent()
            .appendingPathComponent("\(name)-\(Int(width))x\(Int(height)).png")
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: output, options: .atomic)
        print("ANIWOW_UI_SNAPSHOT=\(output.path)")
    }
}
