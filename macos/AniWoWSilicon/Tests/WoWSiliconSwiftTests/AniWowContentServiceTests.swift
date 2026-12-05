import XCTest
@testable import WoWSiliconSwift

final class AniWowContentServiceTests: XCTestCase {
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
}
