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
