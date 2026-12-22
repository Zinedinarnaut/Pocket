import XCTest
@testable import Pocket

final class PanelLayoutTests: XCTestCase {
    private let size = CGSize(width: Theme.width, height: Theme.height)
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let visible = CGRect(x: 0, y: 76, width: 1512, height: 873)

    func testBuiltInCameraStrip() {
        let strip = CGRect(x: 848.5, y: 950, width: 663.5, height: 32)
        let notch = PanelLayout.Notch(screen: screen, visible: visible, rightArea: strip, menuHeight: 24)
        XCTAssertEqual(notch.size, 28)
        XCTAssertEqual(notch.foot.x - notch.size / 2, strip.minX + 5)
        XCTAssertEqual(notch.foot.y - notch.baseline, strip.minY)
        XCTAssertEqual(notch.foot.y + notch.size + notch.baseline, strip.maxY)
    }

    func testMenuWithoutCameraOnSecondaryScreen() {
        let other = CGRect(x: -1920, y: -180, width: 1920, height: 1080)
        let notch = PanelLayout.Notch(screen: other, visible: other, rightArea: nil, menuHeight: 24)
        XCTAssertEqual(notch.foot, CGPoint(x: -960, y: 878))
        let button = CGRect(x: -80, y: 876, width: 24, height: 24)
        let panel = PanelLayout.origin(size: size, screen: other, visible: other, button: button)
        XCTAssertEqual(panel.y + size.height, button.minY - 6)
        XCTAssertEqual(panel.x + size.width, other.maxX - 8)
    }

    func testPanelAnchorsToButtonAndFallsBackWhenUnavailable() {
        let button = CGRect(x: 1030, y: 950, width: 32, height: 32)
        let point = PanelLayout.origin(size: size, screen: screen, visible: visible, button: button)
        XCTAssertEqual(point.x + size.width / 2, button.midX)
        XCTAssertEqual(point.y + size.height, visible.maxY - 6)
        for frame: CGRect? in [nil, .zero, button.offsetBy(dx: 2500, dy: 0)] {
            let fallback = PanelLayout.origin(size: size, screen: screen, visible: visible, button: frame)
            XCTAssertEqual(fallback.x + size.width, visible.maxX - 8)
        }
    }
}
