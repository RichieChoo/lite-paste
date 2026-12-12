import XCTest
@testable import R1Core

final class QuickPanelLayoutTests: XCTestCase {
    func testLaptopKeepsCompactDimensions() {
        let layout = QuickPanelLayout(screenWidth: 1440, screenHeight: 900)
        XCTAssertEqual(layout.cardWidth, 230)
        XCTAssertEqual(layout.cardHeight, 175)
        XCTAssertEqual(layout.panelHeight, 245)
    }
    func testLargeDisplayGrowsModeratelyAndHasUpperLimit() {
        let large = QuickPanelLayout(screenWidth: 2560, screenHeight: 1440)
        XCTAssertGreaterThan(large.cardWidth, 230)
        XCTAssertGreaterThan(large.panelHeight, 245)
        let huge = QuickPanelLayout(screenWidth: 7680, screenHeight: 4320)
        XCTAssertEqual(large, huge)
        XCTAssertLessThanOrEqual(huge.cardWidth, 276)
        XCTAssertLessThanOrEqual(huge.panelHeight, 294)
        XCTAssertGreaterThanOrEqual(huge.panelHeight - huge.cardHeight, 70)
    }
    func testWideButShortScreenDoesNotGrowIntoWorkspace() {
        let layout = QuickPanelLayout(screenWidth: 3440, screenHeight: 900)
        XCTAssertEqual(layout.panelHeight, 245)
    }
    func testInvalidScreenSizeFallsBackToCompactLayout() {
        let baseline = QuickPanelLayout(screenWidth: 1440, screenHeight: 900)
        XCTAssertEqual(QuickPanelLayout(screenWidth: .nan, screenHeight: 900), baseline)
        XCTAssertEqual(QuickPanelLayout(screenWidth: 2000, screenHeight: 0), baseline)
    }
}
