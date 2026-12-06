import Foundation
import XCTest
@testable import WoWSiliconSwift

final class AniWowDownloadLeaseTests: XCTestCase {
    func testTwoDownloadsCannotOwnTheSameArchive() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("client.zip")
        let lease = try AniWowDownloadLease(destination: target)
        XCTAssertThrowsError(try AniWowDownloadLease(destination: target))
        try lease.handle.close()
        let resumed = try AniWowDownloadLease(destination: target)
        try resumed.handle.close()
    }

    func testChildKeepsLockAfterParentClosesItsHandle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("client.zip")
        let lease = try AniWowDownloadLease(destination: target)
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["5"]
        child.standardInput = lease.handle
        try child.run()
        defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
        try lease.handle.close()
        XCTAssertThrowsError(try AniWowDownloadLease(destination: target))
        child.terminate()
        child.waitUntilExit()
        let resumed = try AniWowDownloadLease(destination: target)
        try resumed.handle.close()
    }
}
