import XCTest
@testable import R1Core

final class DistributionLaunchPolicyTests: XCTestCase {
    private func candidate(version: String = "0.1.0", build: String = "25", trusted: Bool = true,
                           id: String = "com.sleepworks.r1") -> InstalledApplicationCandidate {
        InstalledApplicationCandidate(bundleID: id, version: version, build: build, signatureMatches: trusted)
    }
    private func decide(_ candidate: InstalledApplicationCandidate?, image: Bool = true) -> DistributionLaunchDecision {
        DistributionLaunchPolicy.decide(isDistributionImage: image, currentVersion: "0.1.0", currentBuild: "25", installed: candidate)
    }
    func testNormalInstalledAndDeveloperLocationsContinueWithoutAnInstalledCopy() {
        XCTAssertEqual(decide(nil, image: false), .runHere)
    }
    func testImageWithoutInstalledCopyRequiresInstallation() {
        XCTAssertEqual(decide(nil), .requireInstallation)
    }
    func testMatchingInstalledCopyIsOpenedInsteadOfImage() {
        XCTAssertEqual(decide(candidate()), .openInstalledCopy)
    }
    func testNewerInstalledBuildOrVersionIsNeverDowngradedToImage() {
        XCTAssertEqual(decide(candidate(build: "26")), .openInstalledCopy)
        XCTAssertEqual(decide(candidate(version: "0.2.0", build: "1")), .openInstalledCopy)
    }
    func testOldInstalledCopyDoesNotHideAnUnfinishedUpgrade() {
        XCTAssertEqual(decide(candidate(build: "24")), .requireInstallation)
        XCTAssertEqual(decide(candidate(version: "0.0.9", build: "999")), .requireInstallation)
    }
    func testUntrustedOrDifferentApplicationIsNeverLaunched() {
        XCTAssertEqual(decide(candidate(trusted: false)), .requireInstallation)
        XCTAssertEqual(decide(candidate(id: "other.app")), .requireInstallation)
    }
    func testMalformedMetadataRequiresInstallation() {
        XCTAssertEqual(decide(candidate(build: "unknown")), .requireInstallation)
        XCTAssertEqual(decide(candidate(version: "")), .requireInstallation)
    }
    func testFirstLaunchOfCopiedApplicationRevealsItsInstalledLocation() {
        XCTAssertEqual(DistributionLaunchPolicy.decide(isDistributionImage: false,
            currentVersion: "0.1.0", currentBuild: "35", installed: nil,
            isInstalledLocation: true, hasRevealedThisRelease: false), .revealInstalledLocation)
    }
    func testNormalSubsequentLaunchDoesNotKeepOpeningFinder() {
        XCTAssertEqual(DistributionLaunchPolicy.decide(isDistributionImage: false,
            currentVersion: "0.1.0", currentBuild: "35", installed: nil,
            isInstalledLocation: true, hasRevealedThisRelease: true), .runHere)
    }
    func testReadonlyLaunchStillRedirectsEvenIfLocationWasPreviouslyRevealed() {
        XCTAssertEqual(DistributionLaunchPolicy.decide(isDistributionImage: true,
            currentVersion: "0.1.0", currentBuild: "25", installed: candidate(),
            hasRevealedThisRelease: true), .openInstalledCopy)
    }
    func testReadonlyLaunchCannotRunWithoutATrustedInstalledCopy() {
        XCTAssertEqual(DistributionLaunchPolicy.decide(isDistributionImage: true,
            currentVersion: "0.1.0", currentBuild: "35", installed: nil,
            hasRevealedThisRelease: true), .requireInstallation)
    }
    func testRepeatedReadonlyLaunchCannotCreateARedirectionLoop() {
        XCTAssertEqual(DistributionLaunchPolicy.decide(isDistributionImage: true,
            currentVersion: "0.1.0", currentBuild: "25", installed: candidate(),
            hasRedirectedFromReadOnlyLocation: true), .requireInstallation)
    }
}
