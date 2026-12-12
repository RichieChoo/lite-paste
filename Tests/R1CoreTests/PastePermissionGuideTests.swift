import XCTest
@testable import R1Core

@MainActor
final class PastePermissionGuideTests: XCTestCase {
    func testUnavailableChecksNeverReportAuthorization() {
        var result: Bool? = nil
        let status = PastePermissionStatus(check: { result })
        XCTAssertEqual(status.authorization, .unknown)
        XCTAssertFalse(status.isAuthorized)
        result = true; status.refresh()
        XCTAssertEqual(status.authorization, .allowed)
        result = nil; status.refresh()
        XCTAssertEqual(status.authorization, .unknown)
        XCTAssertFalse(status.isAuthorized)
        result = false; status.refresh()
        XCTAssertEqual(status.authorization, .denied)
    }
    func testAuthorizedDefaultsCollapsedAndOtherStatesExpanded() {
        XCTAssertFalse(PastePermissionGuideState(authorization: .allowed).isExpanded)
        XCTAssertTrue(PastePermissionGuideState(authorization: .denied).isExpanded)
        XCTAssertTrue(PastePermissionGuideState(authorization: .unknown).isExpanded)
    }
    func testRepeatedChecksPreserveManualExpansionUntilRealStateChange() {
        var guide = PastePermissionGuideState(authorization: .allowed)
        guide.toggle()
        guide.refresh(authorization: .allowed)
        XCTAssertTrue(guide.isExpanded)
        guide.refresh(authorization: .denied)
        XCTAssertTrue(guide.isExpanded)
        guide.toggle()
        guide.refresh(authorization: .denied)
        XCTAssertFalse(guide.isExpanded)
        guide.refresh(authorization: .allowed)
        XCTAssertFalse(guide.isExpanded)
        guide.refresh(authorization: .unknown)
        XCTAssertTrue(guide.isExpanded)
    }
    func testGrantRevocationAndReopeningRestoreCurrentDefaults() {
        var guide = PastePermissionGuideState(authorization: .denied)
        guide.refresh(authorization: .allowed)
        XCTAssertFalse(guide.isExpanded)
        guide.toggle()
        guide = PastePermissionGuideState(authorization: .allowed)
        XCTAssertFalse(guide.isExpanded)
        guide.refresh(authorization: .denied)
        XCTAssertTrue(guide.isExpanded)
    }
}
