import XCTest
import CoreGraphics
@testable import Pocket

final class DesktopMotionTests: XCTestCase {
    private let screen = CGRect(x: -1400, y: -180, width: 1300, height: 900)
    private let start = CGPoint(x: -750, y: 230)

    func testStaticModesAndRestingStayPut() {
        for placement in Placement.allCases {
            var motion = DesktopMotion(position: start)
            let canWalk = placement == .stay || placement == .notch
            XCTAssertFalse(motion.step(dt: 0.03, placement: placement, bounds: screen,
                                       target: .zero, canWalk: canWalk, size: 84))
            XCTAssertEqual(motion.position, start)
        }
    }

    func testResizeKeepsRestingCompanionOnScreen() {
        let bounds = CGRect(x: 12, y: 24, width: 100, height: 80)
        var motion = DesktopMotion(position: start)
        XCTAssertFalse(motion.step(dt: 0, placement: .stay, bounds: bounds,
                                   target: .zero, canWalk: false, size: 80))
        XCTAssertEqual(motion.position, CGPoint(x: 12, y: 104))
    }

    func testRoamVisitsAllQuadrantsAndResumesAfterEachPause() {
        var motion = DesktopMotion(position: start, seed: 1234)
        let dt = 0.05
        var quadrants = Set<Int>()
        var rest = 0.0
        var departures = 0
        for _ in 0..<4000 {
            let previous = motion.position
            let moved = motion.step(dt: dt, placement: .roam, bounds: screen,
                                    target: .zero, canWalk: true, size: 96)
            let point = motion.position
            XCTAssertTrue((screen.minX...screen.maxX).contains(point.x))
            XCTAssertTrue((screen.minY...screen.maxY).contains(point.y))
            XCTAssertEqual(moved, point != previous)
            guard moved else {
                rest += dt
                continue
            }
            let dx = point.x - previous.x, dy = point.y - previous.y
            XCTAssertLessThanOrEqual(hypot(dx, dy), 150 * CGFloat(dt) + 0.001)
            // Allow a small margin near the boundary between two 45° headings.
            XCTAssertTrue((0..<8).contains(motion.direction))
            let facing = CGFloat(motion.direction) * .pi / 4
            let error = (facing - atan2(dx, -dy)).remainder(dividingBy: 2 * .pi)
            XCTAssertLessThanOrEqual(abs(error), .pi / 6)
            if rest > 0 {
                XCTAssertTrue((0.9...3.1).contains(rest))
                // Count only destinations where the companion stopped.
                quadrants.insert((previous.x > screen.midX ? 1 : 0) + (previous.y > screen.midY ? 2 : 0))
                rest = 0
                departures += 1
                if departures == 5 { break }
            }
        }
        XCTAssertEqual(departures, 5)
        XCTAssertEqual(quadrants, [0, 1, 2, 3])
    }

    func testRoamUsesAllEightDirectionsAndKeepsItsRouteWhileAsleep() {
        var motion = DesktopMotion(position: start, seed: 42)
        var directions = Set<Int>()
        for _ in 0..<12000 {
            if motion.step(dt: 0.1, placement: .roam, bounds: screen, target: .zero, canWalk: true, size: 54) {
                directions.insert(motion.direction)
            }
        }
        XCTAssertEqual(directions, Set(0..<8))

        var uninterrupted = motion
        for _ in 0..<100 {
            XCTAssertFalse(motion.step(dt: 0.1, placement: .roam, bounds: screen,
                                       target: .zero, canWalk: false, size: 54))
            XCTAssertEqual(motion.position, uninterrupted.position)
        }
        for _ in 0..<200 {
            _ = motion.step(dt: 0.1, placement: .roam, bounds: screen, target: .zero, canWalk: true, size: 54)
            _ = uninterrupted.step(dt: 0.1, placement: .roam, bounds: screen, target: .zero, canWalk: true, size: 54)
            XCTAssertEqual(motion.position, uninterrupted.position)
        }
    }

    func testRoamStaysInsideResizedBoundsAndRecoversFromTinyArea() {
        var motion = DesktopMotion(position: start, seed: 1234)
        _ = motion.step(dt: 0.05, placement: .roam, bounds: screen,
                        target: .zero, canWalk: true, size: 96)
        let tiny = CGRect(x: 18, y: 40, width: 1, height: 1)
        let expanded = CGRect(x: 18, y: 40, width: 520, height: 380)
        var furthest: CGFloat = 0
        for bounds in [tiny, expanded] {
            for _ in 0..<400 {
                let previous = motion.position
                _ = motion.step(dt: 0.05, placement: .roam, bounds: bounds,
                                target: .zero, canWalk: true, size: 96)
                XCTAssertTrue((bounds.minX...bounds.maxX).contains(motion.position.x))
                XCTAssertTrue((bounds.minY...bounds.maxY).contains(motion.position.y))
                if bounds == expanded {
                    furthest = max(furthest, hypot(motion.position.x - tiny.minX, motion.position.y - tiny.minY))
                    XCTAssertLessThanOrEqual(hypot(motion.position.x - previous.x,
                                                   motion.position.y - previous.y), 7.501)
                }
            }
        }
        XCTAssertGreaterThan(furthest, 100)
    }

    func testEightDirectionsUseTopDownSheetOrder() {
        let offsets: [(CGFloat, CGFloat)] = [
            (0, -1), (1, -1), (1, 0), (1, 1),
            (0, 1), (-1, 1), (-1, 0), (-1, -1)
        ]
        for (row, offset) in offsets.enumerated() {
            var motion = DesktopMotion(position: start)
            let target = CGPoint(x: start.x + offset.0 * 300, y: start.y + 40 + offset.1 * 300)
            XCTAssertTrue(motion.step(dt: 0.05, placement: .follow, bounds: screen,
                                      target: target, canWalk: true, size: 80))
            XCTAssertEqual(motion.direction, row)
            let dx = motion.position.x - start.x
            let dy = motion.position.y - start.y
            let step = hypot(dx, dy) / hypot(offset.0, offset.1)
            XCTAssertEqual(dx, step * offset.0, accuracy: 0.001)
            XCTAssertEqual(dy, step * offset.1, accuracy: 0.001)
        }
    }

    func testFollowSettlesWithClearanceAndIgnoresSmallMouseChanges() {
        var motion = DesktopMotion(position: start)
        var cursor = CGPoint(x: start.x + 400, y: start.y + 50)
        for _ in 0..<180 {
            _ = motion.step(dt: 0.02, placement: .follow, bounds: screen,
                            target: cursor, canWalk: true, size: 100)
        }
        XCTAssertEqual(motion.position.y, start.y)
        XCTAssertGreaterThan(cursor.x - motion.position.x, 75)
        XCTAssertLessThan(cursor.x - motion.position.x, 130)
        let settled = motion.position
        for dx in [0.0, 8.0, -8.0] {
            let point = CGPoint(x: cursor.x + dx, y: cursor.y)
            XCTAssertFalse(motion.step(dt: 0.02, placement: .follow, bounds: screen,
                                       target: point, canWalk: true, size: 100))
            XCTAssertEqual(motion.position, settled)
        }
        cursor.x += 80
        XCTAssertTrue(motion.step(dt: 0.02, placement: .follow, bounds: screen,
                                  target: cursor, canWalk: true, size: 100))
    }

    func testFollowDoesNotFlickerBetweenAdjacentRowsNearWraparound() {
        var motion = DesktopMotion(position: start)
        for (angle, expected) in [(-20.0, 0), (-24, 0), (-30, 7), (-20, 7), (-15, 0)] {
            let radians = angle * .pi / 180
            let point = CGPoint(x: motion.position.x + sin(radians) * 300,
                                y: motion.position.y + 40 - cos(radians) * 300)
            XCTAssertTrue(motion.step(dt: 0.01, placement: .follow, bounds: screen,
                                      target: point, canWalk: true, size: 80))
            XCTAssertEqual(motion.direction, expected)
        }
    }

    func testInvalidAndLongTicksCannotTeleport() {
        var motion = DesktopMotion(position: start)
        for dt in [0.0, -1, .nan, .infinity] {
            XCTAssertFalse(motion.step(dt: dt, placement: .follow, bounds: screen,
                                       target: .zero, canWalk: true, size: 80))
            XCTAssertEqual(motion.position, start)
        }
        XCTAssertTrue(motion.step(dt: 4800, placement: .follow, bounds: screen,
                                  target: .zero, canWalk: true, size: 80))
        XCTAssertLessThan(hypot(motion.position.x - start.x, motion.position.y - start.y), 50)
    }
}
