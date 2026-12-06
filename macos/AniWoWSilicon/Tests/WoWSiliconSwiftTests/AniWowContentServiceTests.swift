import CryptoKit
import Foundation
import XCTest
@testable import WoWSiliconSwift

final class AniWowContentServiceTests: XCTestCase {
    private final class ProgressRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Double] = []

        func append(_ value: Double) {
            lock.lock()
            values.append(value)
            lock.unlock()
        }

        var last: Double? {
            lock.lock()
            defer { lock.unlock() }
            return values.last
        }
    }

    func testBundledManifestContainsClientReforgedAndAddons() throws {
        let data = try AniWowContentService.shared.loadManifest()
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let client = try XCTUnwrap(root["client"] as? [String: Any])
        XCTAssertEqual(client["bytes"] as? Int, 17_674_749_792)

        let reforged = try XCTUnwrap(root["projectReforged"] as? [String: Any])
        XCTAssertEqual((reforged["patches"] as? [[String: Any]])?.count, 12)
        XCTAssertEqual(
            Set((reforged["patches"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }),
            Set(["A", "B", "C", "D", "E", "G", "I", "M", "N", "P", "S", "U"])
        )
        XCTAssertEqual((root["addons"] as? [[String: Any]])?.count, 4)
    }

    func testManifestLoadsFromPackagedAppResources() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let contents = root.appendingPathComponent("Launcher.app/Contents")
        let resources = contents.appendingPathComponent("Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/AniWow")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>test.launcher</string><key>CFBundleExecutable</key><string>Launcher</string></dict></plist>".utf8)
            .write(to: contents.appendingPathComponent("Info.plist"))
        let expected = try AniWowContentService.shared.loadManifest()
        try expected.write(to: resources.appendingPathComponent("aniwow.macos.json"))
        let app = try XCTUnwrap(Bundle(url: contents.deletingLastPathComponent()))
        XCTAssertEqual(try AniWowContentService.shared.loadManifest(in: app), expected)
    }

    func testMissingPackagedManifestThrowsInsteadOfTrapping() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).bundle")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundle = try XCTUnwrap(Bundle(url: root))
        XCTAssertThrowsError(try AniWowContentService.shared.loadManifest(in: bundle))
    }

    func testAniWowIsDefaultVisibleProfile() throws {
        let manager = VersionManager.makeDefault()
        XCTAssertEqual(manager.currentVersionID, "aniwow")
        XCTAssertNotNil(manager.versions["aniwow"])
        XCTAssertEqual(manager.orderedVersions().first?.id, "aniwow")
        XCTAssertFalse(manager.orderedVersions().contains { $0.id == "vanillasilicon" })
    }

    func testClientUsesManagedApplicationDirectory() {
        XCTAssertEqual(AniWowContentService.managedClientURL.lastPathComponent, "Client")
        XCTAssertEqual(AniWowContentService.managedClientURL.deletingLastPathComponent().lastPathComponent, "AniWoW")
    }

    func testVerifiedDownloadCompletesWithoutReadingAProcessPipe() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("aniwow-download-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let payload = Data(repeating: 0x5a, count: 1024 * 1024)
        let source = root.appendingPathComponent("source.zip")
        let destination = root.appendingPathComponent("destination.zip")
        try payload.write(to: source)

        let digest = SHA256.hash(data: payload)
            .map { String(format: "%02x", $0) }
            .joined()
        let updates = ProgressRecorder()
        try AniWowContentService.shared.downloadVerified(
            url: source.absoluteString,
            destination: destination,
            expectedBytes: Int64(payload.count),
            expectedSha256: digest,
            progress: { fraction, _ in updates.append(fraction) }
        )

        XCTAssertEqual(try Data(contentsOf: destination), payload)
        XCTAssertEqual(updates.last, 1)
    }
}
