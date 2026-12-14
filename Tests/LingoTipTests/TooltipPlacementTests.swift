import XCTest
@testable import LingoTip

final class TooltipPlacementTests: XCTestCase {
    private let desktop = CGRect(x: 0, y: 40, width: 1440, height: 840)
    private let tooltip = CGSize(width: 350, height: 70)

    func testPlacesTooltipBelowAndToTheRightOfCursor() {
        let frame = TooltipPlacement.frame(near: CGPoint(x: 400, y: 500), size: tooltip, within: desktop)

        XCTAssertEqual(frame, CGRect(x: 412, y: 418, width: 350, height: 70))
    }

    func testFlipsAboveAndLeftToAvoidTheDockAndRightEdge() {
        let frame = TooltipPlacement.frame(near: CGPoint(x: 1430, y: 48), size: tooltip, within: desktop)

        XCTAssertEqual(frame, CGRect(x: 1068, y: 60, width: 350, height: 70))
    }

    func testKeepsTooltipOnSecondaryDisplayWithNegativeCoordinates() {
        let secondary = CGRect(x: -1280, y: -950, width: 1280, height: 900)
        let frame = TooltipPlacement.frame(near: CGPoint(x: -5, y: -993), size: tooltip, within: secondary)

        XCTAssertEqual(frame, CGRect(x: -367, y: -950, width: 350, height: 70))
        XCTAssertTrue(secondary.contains(frame))
    }

    func testClampsToVisibleFrameWhenNeitherSideHasEnoughRoom() {
        let narrowScreen = CGRect(x: 300, y: 50, width: 270, height: 200)
        let frame = TooltipPlacement.frame(
            near: CGPoint(x: 440, y: 140),
            size: CGSize(width: 350, height: 400),
            within: narrowScreen
        )

        XCTAssertEqual(frame, narrowScreen)
    }
}
