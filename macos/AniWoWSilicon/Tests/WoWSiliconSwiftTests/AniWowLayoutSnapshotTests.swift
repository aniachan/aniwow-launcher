import AppKit
import SwiftUI
import XCTest
@testable import WoWSiliconSwift

@MainActor
final class AniWowLayoutSnapshotTests: XCTestCase {
    func testMainDashboardRendersAtDefaultAndMinimumSizes() throws {
        try render(width: windowWidth, height: windowHeight, name: "aniwow-main-default")
        try render(
            width: minimumWindowWidth,
            height: minimumWindowHeight,
            name: "aniwow-main-minimum"
        )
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
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hostingView
        window.setContentSize(NSSize(width: windowWidth, height: windowHeight))
        window.contentMinSize = NSSize(width: minimumWindowWidth, height: minimumWindowHeight)
        window.orderFrontRegardless()
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        XCTAssertEqual(window.contentLayoutRect.width, windowWidth, accuracy: 1)
        XCTAssertEqual(window.contentLayoutRect.height, windowHeight, accuracy: 1)
        XCTAssertLessThanOrEqual(hostingView.fittingSize.width, windowWidth + 1)
        XCTAssertLessThanOrEqual(hostingView.fittingSize.height, windowHeight + 1)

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

    private func render(width: CGFloat, height: CGFloat, name: String) throws {
        let viewModel = MainDashboardViewModel.preview
        let content = MainDashboardView(
            viewModel: viewModel,
            wineMigration: viewModel.wineMigration
        )
        .frame(width: width, height: height)
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: width, height: height)
        renderer.scale = 1

        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, Int(width))
        XCTAssertEqual(image.height, Int(height))

        let representation = NSBitmapImageRep(cgImage: image)
        let data = try XCTUnwrap(representation.representation(using: .png, properties: [:]))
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
