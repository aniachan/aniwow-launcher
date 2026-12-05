import AppKit
import SwiftUI
import XCTest
@testable import WoWSiliconSwift

@MainActor
final class AniWowLayoutSnapshotTests: XCTestCase {
    func testMainDashboardRendersAtFixedWindowSize() throws {
        let viewModel = MainDashboardViewModel.preview
        let content = MainDashboardView(
            viewModel: viewModel,
            wineMigration: viewModel.wineMigration
        )
        .frame(width: 1120, height: 700)
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: 1120, height: 700)
        renderer.scale = 1

        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, 1120)
        XCTAssertEqual(image.height, 700)

        let representation = NSBitmapImageRep(cgImage: image)
        let data = try XCTUnwrap(representation.representation(using: .png, properties: [:]))
        let output = URL(fileURLWithPath:
            ProcessInfo.processInfo.environment["ANIWOW_UI_SNAPSHOT"]
                ?? FileManager.default.temporaryDirectory
                    .appendingPathComponent("aniwow-ui-1120x700.png").path
        )
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: output, options: .atomic)
        print("ANIWOW_UI_SNAPSHOT=\(output.path)")
    }
}
