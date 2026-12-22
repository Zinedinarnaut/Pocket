import CoreGraphics
import XCTest
@testable import Pocket

final class GreetingsTests: XCTestCase {
    private func member(_ species: PokemonCompanion, x: CGFloat, y: CGFloat = 240,
                        size: CGFloat = 54, screenX: CGFloat = 0, ready: Bool = true) -> Greetings.Member {
        .init(species: species, body: .init(foot: CGPoint(x: x, y: y), size: size),
              screen: CGRect(x: screenX, y: 0, width: 1512, height: 982), available: ready)
    }

    func testGreetingFacesBothWaysAndTakesTurns() {
        var greetings = Greetings()
        let pair = [member(.zekrom, x: 300), member(.reshiram, x: 385)]
        let start = greetings.update(at: 10, members: pair)
        XCTAssertEqual(start[.zekrom]?.partner, .reshiram)
        XCTAssertEqual(start[.reshiram]?.partner, .zekrom)
        XCTAssertEqual(start[.zekrom]?.direction, 2)
        XCTAssertEqual(start[.reshiram]?.direction, 6)
        XCTAssertEqual(start[.zekrom]?.reaction?.symbol, .notice)
        XCTAssertNil(start[.reshiram]?.reaction)
        let reply = greetings.update(at: 10.95, members: pair.reversed())
        XCTAssertNil(reply[.zekrom]?.reaction)
        XCTAssertEqual(reply[.reshiram]?.reaction?.symbol, .sparkle)
        let end = greetings.update(at: 11.75, members: pair)
        XCTAssertEqual(end[.zekrom]?.reaction?.symbol, .heart)
        XCTAssertEqual(end[.reshiram]?.reaction, end[.zekrom]?.reaction)
        XCTAssertTrue(greetings.update(at: 12.4, members: pair).isEmpty)
    }

    func testCooldownAndSeparationAreBothRequired() {
        var greetings = Greetings()
        let left = member(.pikachu, x: 210)
        let close = [left, member(.eevee, x: 310)]
        let far = [left, member(.eevee, x: 720)]
        XCTAssertTrue(greetings.update(at: 0, members: far).isEmpty)
        XCTAssertEqual(greetings.update(at: 1, members: close).count, 2)
        XCTAssertTrue(greetings.update(at: 30, members: close).isEmpty)
        XCTAssertTrue(greetings.update(at: 31, members: [left, member(.eevee, x: 336)]).isEmpty)
        XCTAssertTrue(greetings.update(at: 32, members: close).isEmpty)
        XCTAssertTrue(greetings.update(at: 33, members: far).isEmpty)
        let next = greetings.update(at: 34, members: close)
        XCTAssertEqual(next[.eevee]?.reaction?.symbol, .note)
        XCTAssertNil(next[.pikachu]?.reaction)
        XCTAssertEqual(greetings.update(at: 34.9, members: close)[.pikachu]?.reaction?.symbol, .note)
        XCTAssertTrue(greetings.update(at: 37, members: far).isEmpty)
        XCTAssertTrue(greetings.update(at: 42, members: close).isEmpty)
        XCTAssertEqual(greetings.update(at: 52, members: close).count, 2)
    }

    func testInterruptionsDoNotLeavePartnerWaiting() {
        let left = member(.zekrom, x: 200)
        let close = [left, member(.reshiram, x: 285)]
        for interrupted in [[left], [left, member(.reshiram, x: 285, ready: false)],
                            [left, member(.reshiram, x: 756)], []] {
            var greetings = Greetings()
            XCTAssertTrue(greetings.update(at: 0, members: interrupted).isEmpty)
            XCTAssertEqual(greetings.update(at: 1, members: close).count, 2)
            XCTAssertTrue(greetings.update(at: 1.1, members: interrupted).isEmpty)
            XCTAssertTrue(greetings.update(at: 1.2, members: interrupted).isEmpty)
        }
    }

    func testThreeIndependentPairsPreferTheNearestAndStayTogether() {
        var greetings = Greetings()
        let party = [member(.pikachu, x: 200), member(.eevee, x: 310),
                     member(.mew, x: 380), member(.mudkip, x: 110),
                     member(.reshiram, x: 910), member(.zekrom, x: 1010)]
        let pairs = greetings.update(at: 20, members: party)
        XCTAssertEqual(pairs.count, 6)
        XCTAssertEqual(pairs[.eevee]?.partner, .mew)
        XCTAssertEqual(pairs[.pikachu]?.partner, .mudkip)
        XCTAssertEqual(pairs[.zekrom]?.partner, .reshiram)
        let fewer = greetings.update(at: 20.4, members: Array(party.dropLast()))
        XCTAssertEqual(fewer.count, 4)
        XCTAssertNil(fewer[.reshiram])
        for (species, pose) in fewer {
            XCTAssertEqual(fewer[pose.partner]?.partner, species)
        }
    }

    func testScreenBoundaryAndBodyCentresAtDifferentSizes() {
        var greetings = Greetings()
        let small = member(.eevee, x: 27, y: 300, size: 44)
        let otherDisplay = member(.zekrom, x: -35, y: 300, screenX: -1512)
        XCTAssertTrue(greetings.update(at: 0, members: [small, otherDisplay]).isEmpty)
        let large = member(.zekrom, x: 187, y: 238, size: 168)
        let poses = greetings.update(at: 1, members: [small, large])
        XCTAssertEqual(poses[.eevee]?.direction, 2)
        XCTAssertEqual(poses[.zekrom]?.direction, 6)
    }

    @MainActor func testOptOutPersistsWithoutChangingTheParty() throws {
        let domain = "Pocket.GreetingTests.\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        let state = PocketState(defaults: defaults)
        XCTAssertTrue(state.greetingsEnabled)
        state.add(.eevee)
        state.greetingsEnabled = false
        let restored = PocketState(defaults: defaults)
        XCTAssertFalse(restored.greetingsEnabled)
        XCTAssertEqual(restored.members, state.members)
    }
}
