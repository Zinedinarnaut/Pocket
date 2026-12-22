import CoreGraphics
import XCTest
@testable import Pocket

final class SpacingTests: XCTestCase {
    private let bounds = CGRect(x: -1200, y: 300, width: 1140, height: 690)

    func testMixedSizesSpawnInClearSpaceOnAnotherDisplay() {
        var others: [Spacing.Neighbour] = []
        for size: CGFloat in [168, 44, 96, 144, 60, 120] {
            let foot = Spacing.spawn(in: bounds, size: size, avoiding: others)
            XCTAssertTrue(bounds.contains(foot))
            for other in others {
                let dx = foot.x - other.foot.x
                let dy = foot.y - other.foot.y + (size - other.size) / 2
                XCTAssertGreaterThan(hypot(dx, dy), (size + other.size) / 2)
            }
            others.append(.init(foot: foot, size: size))
        }
        let tiny = CGRect(x: 200, y: -123, width: 1, height: 1)
        XCTAssertTrue(tiny.contains(Spacing.spawn(in: tiny, size: 168, avoiding: others)))
    }

    func testRestAndClearPathsAreUnchangedAndEdgesCannotBlockTravel() {
        let p = CGPoint(x: bounds.midX, y: bounds.maxY)
        let q = CGPoint(x: p.x + 4, y: p.y)
        let ahead = Spacing.Neighbour(foot: CGPoint(x: p.x + 50, y: p.y), size: 96)
        XCTAssertEqual(Spacing.steer(from: p, to: p, size: 96, in: bounds, avoiding: [ahead]), p)
        XCTAssertEqual(Spacing.steer(from: p, to: q, size: 96, in: bounds, avoiding: [ahead]), q)
        let clear = CGPoint(x: p.x - 4, y: p.y - 4)
        XCTAssertEqual(Spacing.steer(from: p, to: clear, size: 96, in: bounds, avoiding: [ahead]), clear)
    }

    func testHeadOnWalkersPassWithoutSpeedingUp() {
        var a = CGPoint(x: bounds.midX - 200, y: bounds.midY)
        var b = CGPoint(x: bounds.midX + 200, y: bounds.midY)
        for _ in 0..<90 {
            let nextA = Spacing.steer(from: a, to: CGPoint(x: a.x + 4, y: a.y), size: 96, in: bounds,
                                      avoiding: [.init(foot: b, size: 96)])
            let nextB = Spacing.steer(from: b, to: CGPoint(x: b.x - 4, y: b.y), size: 96, in: bounds,
                                      avoiding: [.init(foot: a, size: 96)])
            XCTAssertEqual(hypot(nextA.x - a.x, nextA.y - a.y), 4, accuracy: 0.001)
            XCTAssertEqual(hypot(nextB.x - b.x, nextB.y - b.y), 4, accuracy: 0.001)
            a = nextA
            b = nextB
            XCTAssertGreaterThan(hypot(a.x - b.x, a.y - b.y), 80)
        }
        XCTAssertGreaterThan(a.x, b.x)
        XCTAssertGreaterThan(a.y, b.y)
    }

    func testFollowSettlesWhenANeighbourIsJustBeyondTheTarget() {
        var motion = DesktopMotion(position: CGPoint(x: bounds.midX - 400, y: bounds.midY), seed: 17)
        let target = CGPoint(x: bounds.midX, y: bounds.midY + 48)
        let other = Spacing.Neighbour(foot: CGPoint(x: bounds.midX + 35, y: bounds.midY), size: 96)
        for frame in 0..<180 {
            let previous = motion.position
            let moving = motion.step(dt: 1.0 / 60, placement: .follow, bounds: bounds,
                                     target: target, canWalk: true, size: 96)
            motion.position = Spacing.steer(from: previous, to: motion.position, size: 96,
                                            in: bounds, avoiding: [other])
            XCTAssertGreaterThanOrEqual(motion.position.x, previous.x)
            if frame >= 120 {
                XCTAssertFalse(moving)
                XCTAssertEqual(motion.position, previous)
            }
        }
        XCTAssertEqual(hypot(motion.position.x - target.x, motion.position.y - bounds.midY), 88, accuracy: 0.3)
    }
}
