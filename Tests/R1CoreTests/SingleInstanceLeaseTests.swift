import XCTest
@testable import R1Core

@MainActor
final class SingleInstanceLeaseTests: XCTestCase {
    private func directory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("r1-instance-" + UUID().uuidString) }

    func testDifferentLaunchesCompeteForTheSameLock() throws {
        let directory = directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("instance.lock")
        let first = try SingleInstanceLease(fileURL: file)
        let second = try SingleInstanceLease(fileURL: file)
        XCTAssertTrue(first.isOwner)
        XCTAssertFalse(second.isOwner)
        let third = try SingleInstanceLease(fileURL: file)
        XCTAssertFalse(third.isOwner)
    }
    func testCleanExitAllowsNextLaunchWithoutDeletingLockFile() throws {
        let directory = directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("instance.lock")
        var first: SingleInstanceLease? = try SingleInstanceLease(fileURL: file)
        XCTAssertTrue(first!.isOwner)
        first = nil
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        let replacement = try SingleInstanceLease(fileURL: file)
        XCTAssertTrue(replacement.isOwner)
    }
    func testFailedContenderDoesNotReleaseCurrentOwner() throws {
        let directory = directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("instance.lock")
        let owner = try SingleInstanceLease(fileURL: file)
        var contender: SingleInstanceLease? = try SingleInstanceLease(fileURL: file)
        XCTAssertFalse(contender!.isOwner)
        contender = nil
        XCTAssertFalse(try SingleInstanceLease(fileURL: file).isOwner)
        XCTAssertTrue(owner.isOwner)
    }
    func testLockIsPrivateAndDoesNotFollowSymbolicLinks() throws {
        let directory = directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("instance.lock")
        let owner = try SingleInstanceLease(fileURL: file)
        XCTAssertTrue(owner.isOwner)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let link = directory.appendingPathComponent("redirect.lock")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        XCTAssertThrowsError(try SingleInstanceLease(fileURL: link))
    }
}
