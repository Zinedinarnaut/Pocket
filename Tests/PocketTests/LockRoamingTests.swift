import CoreGraphics
import XCTest
@testable import Pocket

final class LockRoamingTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private func member(_ species: PokemonCompanion, x: CGFloat, y: CGFloat = 460,
                        size: CGFloat = 54, screen: CGRect? = nil) -> LockRoaming.Member {
        .init(species: species, screen: screen ?? display, position: CGPoint(x: x, y: y), size: size)
    }

    private func checkBounds(_ frame: LockRoaming.Frame, on screen: CGRect,
                             file: StaticString = #filePath, line: UInt = #line) {
        let point = frame.position
        let halfWidth = ceil(frame.size * 1.10) / 2
        XCTAssertGreaterThan(point.x - halfWidth, screen.minX, file: file, line: line)
        XCTAssertLessThan(point.x + halfWidth, screen.maxX, file: file, line: line)
        XCTAssertGreaterThan(point.y - ceil(frame.size * 0.08), screen.minY + 0.30 * screen.height,
                             file: file, line: line)
        XCTAssertLessThan(point.y + ceil(frame.size * 1.54), screen.minY + 0.68 * screen.height,
                          file: file, line: line)
        XCTAssertTrue((0..<8).contains(frame.direction), file: file, line: line)
    }

    func testCrowdedPartySpawnsApartAndKeepsWholeSurfaceInsideStrip() throws {
        var roaming = LockRoaming()
        let species: [PokemonCompanion] = [.eevee, .pikachu, .gengar, .mew, .reshiram, .zekrom]
        let members = species.map { member($0, x: 1500, y: 960) }
        let start = roaming.step(at: 0, members: members, greetingsEnabled: true)
        XCTAssertEqual(start.count, members.count)
        for (i, pokemon) in species.enumerated() {
            let a = try XCTUnwrap(start[pokemon])
            XCTAssertEqual(a.size, 54)
            checkBounds(a, on: display)
            for partner in species.dropFirst(i + 1) {
                let b = try XCTUnwrap(start[partner])
                XCTAssertGreaterThan(hypot(a.position.x - b.position.x, a.position.y - b.position.y), 54)
            }
        }
        var moved = Set<PokemonCompanion>()
        for tick in 1...600 {
            let frames = roaming.step(at: Double(tick) / 20, members: members, greetingsEnabled: true)
            for (pokemon, frame) in frames {
                checkBounds(frame, on: display)
                if frame.moving { moved.insert(pokemon) }
            }
        }
        XCTAssertEqual(moved, Set(species))
    }

    func testDesktopPositionOnlySeedsANewSession() throws {
        var roaming = LockRoaming()
        let original = member(.gengar, x: 200)
        let updated = member(.gengar, x: 1150)
        let first = roaming.step(at: 1, members: [original], greetingsEnabled: false)
        XCTAssertEqual(first[.gengar]?.position, original.position)
        let next = roaming.step(at: 1.05, members: [updated], greetingsEnabled: false)
        let point = try XCTUnwrap(next[.gengar]?.position)
        XCTAssertLessThan(hypot(point.x - original.position.x, point.y - original.position.y), 8)
        XCTAssertNotEqual(point, original.position)
        XCTAssertTrue(roaming.step(at: 2, members: [], greetingsEnabled: true).isEmpty)
        let restored = roaming.step(at: 100, members: [updated], greetingsEnabled: false)
        XCTAssertEqual(restored[.gengar]?.position, updated.position)
        XCTAssertEqual(restored[.gengar]?.moving, false)
    }

    func testNeighbouringScreensStaySeparateAndResizingKeepsTheSpriteInBounds() throws {
        var roaming = LockRoaming()
        let other = display.offsetBy(dx: -display.width, dy: -100)
        // Close enough for a greeting geometrically, but on different displays.
        let members = [member(.pikachu, x: 50), member(.eevee, x: -50, screen: other)]
        for tick in 0...300 {
            let frames = roaming.step(at: Double(tick) / 20, members: members, greetingsEnabled: true)
            XCTAssertTrue(frames.values.allSatisfy { !$0.isGreeting && $0.reaction == nil })
            for item in members { checkBounds(try XCTUnwrap(frames[item.species]), on: item.screen) }
        }
        let small = CGRect(x: -960, y: -540, width: 960, height: 540)
        let large = member(.eevee, x: 2000, y: -3000, size: 168, screen: small)
        let resized = roaming.step(at: 16, members: [large], greetingsEnabled: true)
        let frame = try XCTUnwrap(resized[.eevee])
        XCTAssertEqual(resized.count, 1)
        XCTAssertLessThan(frame.size, large.size)
        checkBounds(frame, on: small)
        let invalid = member(.eevee, x: 0, screen: .zero)
        XCTAssertTrue(roaming.step(at: 17, members: [invalid], greetingsEnabled: true).isEmpty)
    }

    func testGreetingStopsBothRoutesAndStaysLocalToTheSession() throws {
        let pair = [member(.zekrom, x: 600), member(.reshiram, x: 680)]
        var roaming = LockRoaming()
        let start = roaming.step(at: 10, members: pair, greetingsEnabled: true)
        XCTAssertEqual(start[.zekrom]?.direction, 2)
        XCTAssertEqual(start[.reshiram]?.direction, 6)
        XCTAssertEqual(start[.zekrom]?.reaction?.symbol, .notice)
        let reply = roaming.step(at: 10.95, members: pair.reversed(), greetingsEnabled: true)
        XCTAssertEqual(reply[.reshiram]?.reaction?.symbol, .sparkle)
        for item in pair {
            let frame = try XCTUnwrap(reply[item.species])
            XCTAssertTrue(frame.isGreeting)
            XCTAssertFalse(frame.moving)
            XCTAssertEqual(frame.position, item.position)
        }
        let disabled = roaming.step(at: 11, members: pair, greetingsEnabled: false)
        XCTAssertTrue(disabled.values.allSatisfy { $0.moving && !$0.isGreeting && $0.reaction == nil })
        _ = roaming.step(at: 12, members: [], greetingsEnabled: false)
        let fresh = roaming.step(at: 12.1, members: pair, greetingsEnabled: true)
        XCTAssertEqual(fresh[.zekrom]?.reaction?.symbol, .notice)
        let solo = roaming.step(at: 12.2, members: [pair[0]], greetingsEnabled: true)
        XCTAssertEqual(solo[.zekrom]?.isGreeting, false)
        XCTAssertNil(solo[.reshiram])
    }
}
