import XCTest
@testable import R1Core

@MainActor
final class DirectPasteTests: XCTestCase {
    final class Destination: DirectPasteAccess {
        var isAuthorized = true
        var ownPID: Int32 = 10
        var frontmostPID: Int32? = 10
        var targetIsRunning = true
        var targetHasFocus = true
        var activationSucceeds = true
        var postingSucceeds = true
        var automaticallyFocus = true
        var sent: [Int32] = []
        var activations: [Int32] = []
        func isRunning(_ pid: Int32) -> Bool { targetIsRunning }
        func isDestinationFocused(_ pid: Int32) -> Bool { targetHasFocus && frontmostPID == pid }
        func activate(_ pid: Int32) -> Bool {
            activations.append(pid)
            if activationSucceeds && automaticallyFocus { frontmostPID = pid }
            return activationSucceeds
        }
        func sendPaste(_ pid: Int32) -> Bool { sent.append(pid); return postingSucceeds }
    }

    func testRecoveryDistinguishesCopyFromPasteAndNeverRetries() async {
        let access = Destination()
        access.postingSucceeds = false
        let result = await DirectPasteCoordinator(access: access).perform(targetPID: 20,
            copy: { true }, dismiss: {})
        XCTAssertEqual(result, .eventFailed)
        XCTAssertEqual(access.sent, [20])
        for failure in [result, .noDestination, .activationFailed, .focusChanged] {
            XCTAssertTrue(failure.recoveryMessage?.contains("已复制") == true)
            XCTAssertTrue(failure.recoveryMessage?.contains("未粘贴") == true)
        }
        XCTAssertTrue(DirectPasteResult.copyFailed.recoveryMessage?.contains("复制失败") == true)
        for other in [DirectPasteResult.cancelled, .submitted, .permissionRequired] {
            XCTAssertNil(other.recoveryMessage)
        }
    }

    func testDeniedPermissionCopiesAndClosesWithoutInjecting() async {
        let access = Destination(); access.isAuthorized = false
        let service = DirectPasteCoordinator(access: access)
        var sequence: [String] = []
        let result = await service.perform(targetPID: 20,
            copy: { sequence.append("copy"); return true }, dismiss: { sequence.append("dismiss") })
        XCTAssertEqual(result, .permissionRequired)
        XCTAssertEqual(sequence, ["copy", "dismiss"])
        XCTAssertTrue(access.activations.isEmpty)
        XCTAssertTrue(access.sent.isEmpty)
    }

    func testMissingOrOwnTargetNeverInjects() async {
        let access = Destination()
        let service = DirectPasteCoordinator(access: access)
        for pid: Int32? in [nil, 10] {
            var sequence: [String] = []
            let result = await service.perform(targetPID: pid,
                copy: { sequence.append("copy"); return true }, dismiss: { sequence.append("dismiss") })
            XCTAssertEqual(result, .noDestination)
            XCTAssertEqual(sequence, ["copy", "dismiss"])
        }
        XCTAssertTrue(access.sent.isEmpty)
    }

    func testCopyFailureNeverActivatesTarget() async {
        let access = Destination()
        var dismissed = false
        let result = await DirectPasteCoordinator(access: access).perform(targetPID: 20, copy: { false }, dismiss: { dismissed = true })
        XCTAssertEqual(result, .copyFailed)
        XCTAssertTrue(dismissed)
        XCTAssertTrue(access.activations.isEmpty)
        XCTAssertTrue(access.sent.isEmpty)
    }

    func testPasteOnlyAfterCopyDismissAndOriginalFocusRestored() async {
        let access = Destination()
        var sequence: [String] = []
        let result = await DirectPasteCoordinator(access: access).perform(targetPID: 20,
            copy: { sequence.append("copy"); return true }, dismiss: { sequence.append("dismiss") })
        XCTAssertEqual(result, .submitted)
        XCTAssertEqual(sequence, ["copy", "dismiss"])
        XCTAssertEqual(access.activations, [20])
        XCTAssertEqual(access.sent, [20])
    }

    func testNonactivatingPanelKeepsOriginalAppActiveWithoutReactivatingIt() async {
        let access = Destination()
        access.frontmostPID = 20
        access.activationSucceeds = false
        let result = await DirectPasteCoordinator(access: access).perform(targetPID: 20, copy: { true }, dismiss: {})
        XCTAssertEqual(result, .submitted)
        XCTAssertTrue(access.activations.isEmpty)
        XCTAssertEqual(access.sent, [20])
    }

    func testDestinationLosingFocusDuringFinalCheckDoesNotReceivePaste() async {
        let access = Destination(); access.targetHasFocus = false
        let result = await DirectPasteCoordinator(access: access).perform(targetPID: 20, copy: { true }, dismiss: {})
        XCTAssertEqual(result, .focusChanged)
        XCTAssertTrue(access.sent.isEmpty)
    }

    func testFocusChangeDuringDismissalDoesNotReactivateOrPasteIntoOriginalApp() async {
        let access = Destination()
        access.frontmostPID = 20
        let result = await DirectPasteCoordinator(access: access).perform(targetPID: 20,
            copy: { true }, dismiss: { access.frontmostPID = 30 })
        XCTAssertEqual(result, .focusChanged)
        XCTAssertTrue(access.activations.isEmpty)
        XCTAssertTrue(access.sent.isEmpty)
    }

    func testUnknownForegroundDuringDismissalDoesNotActivateLastEditor() async {
        let access = Destination()
        let result = await DirectPasteCoordinator(access: access).perform(targetPID: 20,
            copy: { true }, dismiss: { access.frontmostPID = nil })
        XCTAssertEqual(result, .focusChanged)
        XCTAssertTrue(access.activations.isEmpty)
        XCTAssertTrue(access.sent.isEmpty)
    }

    func testAnotherAppTakingFocusWhileWaitingNeverReceivesPaste() async {
        let access = Destination(); access.automaticallyFocus = false
        let service = DirectPasteCoordinator(access: access, pause: { access.frontmostPID = 30 })
        let result = await service.perform(targetPID: 20, copy: { true }, dismiss: {})
        XCTAssertEqual(result, .focusChanged)
        XCTAssertTrue(access.sent.isEmpty)
    }

    func testCopyReplacedBeforeActivationDoesNotSwitchApps() async {
        let access = Destination()
        let result = await DirectPasteCoordinator(access: access).perform(targetPID: 20,
            copy: { true }, isCopyCurrent: { false }, dismiss: {})
        XCTAssertEqual(result, .copyReplaced)
        XCTAssertTrue(result.recoveryMessage?.contains("未粘贴") == true)
        XCTAssertTrue(access.activations.isEmpty)
        XCTAssertTrue(access.sent.isEmpty)
    }

    func testCopyReplacedWhileWaitingNeverSendsPaste() async {
        let access = Destination()
        access.automaticallyFocus = false
        var current = true
        let service = DirectPasteCoordinator(access: access, pause: {
            current = false
            access.frontmostPID = 20
        })
        let result = await service.perform(targetPID: 20, copy: { true },
            isCopyCurrent: { current }, dismiss: {})
        XCTAssertEqual(result, .copyReplaced)
        XCTAssertEqual(access.activations, [20])
        XCTAssertTrue(access.sent.isEmpty)
    }

    func testCancelledFocusWaitDoesNotPasteOrLeakIntoNextDestination() async {
        let access = Destination()
        access.automaticallyFocus = false
        let service = DirectPasteCoordinator(access: access, pause: {
            access.frontmostPID = 20
            withUnsafeCurrentTask { $0?.cancel() }
        })
        let pending = Task { @MainActor in
            await service.perform(targetPID: 20, copy: { true }, dismiss: {})
        }
        let cancelled = await pending.value
        XCTAssertEqual(cancelled, .cancelled)
        XCTAssertNil(cancelled.recoveryMessage)
        XCTAssertTrue(access.sent.isEmpty)
        access.frontmostPID = 30
        let next = await service.perform(targetPID: 30, copy: { true }, dismiss: {})
        XCTAssertEqual(next, .submitted)
        XCTAssertEqual(access.sent, [30])
    }

    func testTerminatedDestinationNeverReceivesPaste() async {
        let access = Destination(); access.targetIsRunning = false
        let result = await DirectPasteCoordinator(access: access).perform(targetPID: 20, copy: { true }, dismiss: {})
        XCTAssertEqual(result, .noDestination)
        XCTAssertTrue(access.sent.isEmpty)
    }
}
