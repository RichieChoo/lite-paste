import XCTest
@testable import R1Core

@MainActor
final class PastePermissionStatusTests: XCTestCase {
    func testAutomaticPasteSettingsReflectPostEventRatherThanAXReadPrivilege() {
        var snapshot = PasteAuthorizationSnapshot(accessibilityTrusted: true, eventPostingAllowed: true)
        let settings = PastePermissionStatus(check: { snapshot.isPermissionEnabled })
        XCTAssertTrue(settings.isAuthorized)
        snapshot = PasteAuthorizationSnapshot(accessibilityTrusted: false, eventPostingAllowed: true)
        settings.refresh()
        XCTAssertTrue(settings.isAuthorized, "PostEvent is sufficient even when sandboxed AX access is unavailable")
        XCTAssertTrue(snapshot.canPaste)
        snapshot = PasteAuthorizationSnapshot(accessibilityTrusted: true, eventPostingAllowed: false)
        settings.refresh()
        XCTAssertFalse(settings.isAuthorized, "AX trust must not falsely report that automatic paste is available")
        XCTAssertFalse(snapshot.canPaste)
    }
    func testKeyboardPasteRequiresEventPostingPermissionRatherThanAXReadAccess() {
        let postingOnly = PasteAuthorizationSnapshot(accessibilityTrusted: false, eventPostingAllowed: true)
        XCTAssertTrue(postingOnly.canPaste)
        let accessibilityOnly = PasteAuthorizationSnapshot(accessibilityTrusted: true, eventPostingAllowed: false)
        XCTAssertFalse(accessibilityOnly.canPaste)
    }
    func testNoKeyboardEventsCanBePostedWithoutSystemPermission() {
        let denied = PasteAuthorizationSnapshot(accessibilityTrusted: false, eventPostingAllowed: false)
        XCTAssertFalse(denied.canPaste)
        let allowed = PasteAuthorizationSnapshot(accessibilityTrusted: true, eventPostingAllowed: true)
        XCTAssertTrue(allowed.canPaste)
    }
    func testLaunchAutomaticallyChecksCurrentPermission() {
        var checks = 0
        let denied = PastePermissionStatus(check: { checks += 1; return false })
        XCTAssertEqual(checks, 1)
        XCTAssertFalse(denied.isAuthorized)
        let allowed = PastePermissionStatus(check: { true })
        XCTAssertTrue(allowed.isAuthorized)
    }
    func testReturningAfterGrantRefreshesPreviouslyDeniedStatus() {
        var granted = false
        let status = PastePermissionStatus(check: { granted })
        granted = true
        status.refresh()
        XCTAssertTrue(status.isAuthorized)
    }
    func testUnchangedPermissionOffersRestartOnlyOnceAfterLeaving() {
        let status = PastePermissionStatus(check: { false })
        XCTAssertFalse(status.returnFromSettings())
        status.beginSettingsVisit()
        XCTAssertFalse(status.returnFromSettings(), "Opening alone is not a completed visit")
        status.leaveForSettings()
        XCTAssertTrue(status.returnFromSettings())
        XCTAssertFalse(status.returnFromSettings())
    }
    func testLiveGrantUpdatesStatusWithoutRestartingAndCancelledVisitIsIgnored() {
        var granted = false
        let status = PastePermissionStatus(check: { granted })
        status.beginSettingsVisit()
        status.leaveForSettings()
        granted = true
        XCTAssertFalse(status.returnFromSettings())
        XCTAssertTrue(status.isAuthorized)
        granted = false
        status.beginSettingsVisit()
        status.leaveForSettings()
        status.cancelSettingsVisit()
        XCTAssertFalse(status.returnFromSettings())
    }
    func testRevokedPermissionIsRecheckedRatherThanCachedAsAllowed() {
        var granted = true
        let status = PastePermissionStatus(check: { granted })
        granted = false
        status.refresh()
        XCTAssertFalse(status.isAuthorized)
    }
    func testStartupShowsPermissionGuidanceOnlyWhenPermissionIsMissing() {
        var opens = 0
        let denied = PastePermissionStatus(check: { false })
        denied.handleLaunch { opens += 1 }
        XCTAssertEqual(opens, 1)
        let allowed = PastePermissionStatus(check: { true })
        allowed.handleLaunch { XCTFail("Authorized startup must not show guidance") }
    }
    func testStartupRedirectOccursAtMostOnceAndReturnOnlyRefreshesState() {
        var granted = false
        var opens = 0
        let status = PastePermissionStatus(check: { granted })
        status.handleLaunch { opens += 1 }
        status.handleLaunch { opens += 1 }
        granted = true
        status.refresh()
        XCTAssertTrue(status.isAuthorized)
        granted = false
        status.refresh()
        status.handleLaunch { opens += 1 }
        XCTAssertEqual(opens, 1)
    }

}
