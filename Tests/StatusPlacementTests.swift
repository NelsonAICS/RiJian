import XCTest

final class StatusPlacementTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    private let right = CGRect(x: 956, y: 1085, width: 772, height: 32)

    func testNotchAndPartiallyObstructedItemsAreRejected() {
        for x in [809, 942, 955] {
            let item = CGRect(x: x, y: 1084, width: 38, height: 33)
            XCTAssertFalse(StatusPlacement.fits(item, screen: display, rightArea: right))
        }
    }
    func testRightMenuAcceptsOnePointTallerStatusWindow() {
        for x in [956, 1347, 1690] {
            let item = CGRect(x: x, y: 1084, width: 38, height: 33)
            XCTAssertTrue(StatusPlacement.fits(item, screen: display, rightArea: right))
        }
    }
    func testExternalScreenUsesItsOwnCoordinates() {
        let external = CGRect(x: -1194, y: 283, width: 1194, height: 834)
        let item = CGRect(x: -320, y: 1092, width: 31, height: 25)
        XCTAssertTrue(StatusPlacement.fits(item, screen: external, rightArea: nil))
        XCTAssertFalse(StatusPlacement.fits(item, screen: display, rightArea: right))
    }
    func testRejectsPlaceholderAndOffscreenPositions() {
        for item in [
            CGRect.zero, CGRect(x: 0, y: -33, width: 38, height: 33),
            CGRect(x: 1720, y: 1084, width: 38, height: 33),
        ] {
            XCTAssertFalse(StatusPlacement.fits(item, screen: display, rightArea: right))
        }
    }
}
