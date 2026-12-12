import XCTest
@testable import R1Core

@MainActor private final class FakeLoginItemService: LaunchAtLoginManaging {
    var state: LaunchAtLoginState = .disabled
    var registrationResult: LaunchAtLoginState = .enabled
    var registrations = 0
    var removals = 0
    var fail = false
    enum Failure: Error { case failed }
    func register() throws {
        registrations += 1
        if fail { throw Failure.failed }
        state = registrationResult
    }
    func unregister() async throws {
        removals += 1
        if fail { throw Failure.failed }
        state = .disabled
    }
}

@MainActor final class LaunchAtLoginTests: XCTestCase {
    func testInitializationAndRefreshNeverRegisterOrRemoveAnything() {
        let service = FakeLoginItemService()
        let model = LaunchAtLoginController(service: service)
        XCTAssertEqual(model.state, .disabled)
        service.state = .enabled
        model.refresh()
        XCTAssertEqual(model.state, .enabled)
        XCTAssertEqual(service.registrations, 0)
        XCTAssertEqual(service.removals, 0)
    }
    func testExplicitToggleRegistersAndUnregistersAndDoesNotRepeatNoOp() async {
        let service = FakeLoginItemService()
        let model = LaunchAtLoginController(service: service)
        await model.setEnabled(true)
        XCTAssertEqual(model.state, .enabled)
        await model.setEnabled(true)
        XCTAssertEqual(service.registrations, 1)
        await model.setEnabled(false)
        XCTAssertEqual(model.state, .disabled)
        XCTAssertEqual(service.removals, 1)
        XCTAssertFalse(model.isBusy)
    }
    func testSystemApprovalRemainsPendingRatherThanPretendingEnabled() async {
        let service = FakeLoginItemService()
        service.registrationResult = .requiresApproval
        let model = LaunchAtLoginController(service: service)
        await model.setEnabled(true)
        XCTAssertEqual(model.state, .requiresApproval)
        XCTAssertTrue(model.state.isRequested)
        await model.setEnabled(false)
        XCTAssertEqual(model.state, .disabled)
    }
    func testRegistrationFailurePreservesActualStateAndCanRetry() async {
        let service = FakeLoginItemService()
        let model = LaunchAtLoginController(service: service)
        service.fail = true
        await model.setEnabled(true)
        XCTAssertEqual(model.state, .disabled)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertFalse(model.isBusy)
        service.fail = false
        await model.setEnabled(true)
        XCTAssertEqual(model.state, .enabled)
        XCTAssertNil(model.errorMessage)
    }
    func testUnregisterFailureDoesNotShowDisabledWhenSystemStillEnabled() async {
        let service = FakeLoginItemService()
        service.state = .enabled; service.fail = true
        let model = LaunchAtLoginController(service: service)
        await model.setEnabled(false)
        XCTAssertEqual(model.state, .enabled)
        XCTAssertNotNil(model.errorMessage)
    }
    func testUnavailableServiceNeverAttemptsRegistration() async {
        let service = FakeLoginItemService(); service.state = .unavailable
        let model = LaunchAtLoginController(service: service)
        await model.setEnabled(true)
        XCTAssertEqual(service.registrations, 0)
        XCTAssertEqual(model.state, .unavailable)
    }
    func testMissingServiceCanBeRegisteredAfterInstallation() async {
        let service = FakeLoginItemService(); service.state = .notFound
        let model = LaunchAtLoginController(service: service)
        XCTAssertFalse(model.state.isRequested)
        XCTAssertTrue(model.state.canChange)
        await model.setEnabled(true)
        XCTAssertEqual(service.registrations, 1)
        XCTAssertEqual(model.state, .enabled)
    }
    func testMissingServiceFailureRemainsOffAndAllowsExplicitRetry() async {
        let service = FakeLoginItemService(); service.state = .notFound; service.fail = true
        let model = LaunchAtLoginController(service: service)
        await model.setEnabled(true)
        XCTAssertEqual(service.registrations, 1)
        XCTAssertEqual(model.state, .notFound)
        XCTAssertFalse(model.state.isRequested)
        XCTAssertNotNil(model.errorMessage)
        service.fail = false
        await model.setEnabled(true)
        XCTAssertEqual(service.registrations, 2)
        XCTAssertEqual(model.state, .enabled)
        XCTAssertNil(model.errorMessage)
    }
    func testUninstalledApplicationCannotRegisterAndRefreshAfterMovingAllowsIt() async {
        let service = FakeLoginItemService(); service.state = .requiresInstallation
        let model = LaunchAtLoginController(service: service)
        await model.setEnabled(true)
        XCTAssertEqual(service.registrations, 0)
        service.state = .notFound
        model.refresh()
        await model.setEnabled(true)
        XCTAssertEqual(service.registrations, 1)
    }
    func testInstallationLocationChecksSystemAndUserApplicationsWithPathBoundaries() {
        let directories = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/Users/tester/Applications")]
        for path in ["/Applications/r1.app", "/Applications/Tools/r1.app", "/Users/tester/Applications/r1.app"] {
            XCTAssertTrue(LaunchAtLoginLocation.isInstalled(application: URL(fileURLWithPath: path), directories: directories), path)
        }
        for path in ["/Applications-copy/r1.app", "/Users/tester/Downloads/r1.app", "/Volumes/r1 build32/r1.app", "/private/var/folders/test/AppTranslocation/random/d/r1.app"] {
            XCTAssertFalse(LaunchAtLoginLocation.isInstalled(application: URL(fileURLWithPath: path), directories: directories), path)
        }
    }
}
