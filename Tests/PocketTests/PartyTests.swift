import XCTest
import CoreGraphics
@testable import Pocket

final class PartyTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let domain = "Pocket.PartyTests.\(UUID())"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: domain) }
        return try XCTUnwrap(UserDefaults(suiteName: domain))
    }

    @MainActor func testLockRoamingIsOptInAndIndependentOfParty() throws {
        let defaults = try isolatedDefaults()
        let state = PocketState(defaults: defaults)
        XCTAssertFalse(state.lockScreenRoaming)
        state.add(.gengar)
        state.lockScreenRoaming = true
        let restored = PocketState(defaults: defaults)
        XCTAssertTrue(restored.lockScreenRoaming)
        XCTAssertEqual(restored.members, state.members)
        restored.lockScreenRoaming = false
        XCTAssertFalse(PocketState(defaults: defaults).lockScreenRoaming)
    }

    @MainActor func testUpgradeKeepsOneCompanionAndItsPosition() throws {
        let defaults = try isolatedDefaults()
        let old = Settings(species: .gengar, activity: .auto, placement: .follow, size: 129,
                           shown: false, clickThrough: true, motion: .smooth,
                           scene: .moonlight, favourites: [.eevee, .gengar])
        let point = CGPoint(x: -340, y: 280)
        let data = try JSONEncoder().encode(old)
        defaults.set(data, forKey: "settings.v1")
        defaults.set(try JSONEncoder().encode(point), forKey: "position")

        let state = PocketState(defaults: defaults)
        XCTAssertEqual(state.members, [old])
        XCTAssertEqual(state.selected, .gengar)
        XCTAssertEqual(state.savedPosition, point)
        XCTAssertEqual(defaults.data(forKey: "settings.v1"), data)

        // Once migrated, later launches must use the party snapshot.
        defaults.removeObject(forKey: "settings.v1")
        defaults.removeObject(forKey: "position")
        let restored = PocketState(defaults: defaults)
        XCTAssertEqual(restored.members, [old])
        XCTAssertEqual(restored.savedPosition, point)
    }

    @MainActor func testAddUnhidesPartyAndKeepsMemberSettingsIndependent() throws {
        let defaults = try isolatedDefaults()
        let state = PocketState(defaults: defaults)
        state.settings.act(.auto)
        state.settings.size = 123
        state.settings.shown = false
        state.adding = true
        state.browsing = true
        state.add(.eevee)
        XCTAssertFalse(state.browsing)
        XCTAssertFalse(state.adding)
        XCTAssertEqual(state.selected, .eevee)
        XCTAssertTrue(state.members.allSatisfy(\.shown))
        XCTAssertEqual(state.settings.size, 123)
        XCTAssertEqual(state.settings.activity, .walk)
        XCTAssertEqual(state.settings.placement, .roam)
        XCTAssertEqual(state.members.first?.activity, .auto)

        state.settings.size = 70
        state.settings.motion = .smooth
        state.toggleFavourite(.reshiram)
        state.update(.pikachu) {
            $0.act(.sleep)
            $0.shown = false
            $0.clickThrough = true
            $0.scene = .daylight
        }
        XCTAssertTrue(state.members.allSatisfy {
            !$0.shown && $0.clickThrough && $0.motion == .smooth &&
                $0.scene == .daylight && $0.favourites == [.reshiram]
        })
        XCTAssertEqual(state.members.map(\.size), [123, 70])
        XCTAssertEqual(state.members.map(\.activity), [.sleep, .walk])
        XCTAssertEqual(state.members.map(\.placement), [.stay, .roam])
        let restored = PocketState(defaults: defaults)
        XCTAssertEqual(restored.members, state.members)
        XCTAssertEqual(restored.selected, .eevee)
    }

    @MainActor func testDistinctMembersAndNonemptySelectionAtBothLimits() throws {
        let state = PocketState(defaults: try isolatedDefaults())
        let full: [PokemonCompanion] = [.pikachu, .eevee, .mew, .gengar, .mudkip, .reshiram]
        for pokemon in full { state.add(pokemon) }
        state.add(.zekrom)
        XCTAssertEqual(PocketState.limit, 6)
        XCTAssertEqual(state.members.map(\.species), full)
        state.select(.zekrom)
        XCTAssertEqual(state.selected, .reshiram)
        state.remove(.eevee)
        XCTAssertEqual(state.selected, .reshiram)
        for pokemon in full.reversed() {
            state.remove(pokemon)
            XCTAssertTrue(state.members.contains { $0.species == state.selected })
        }
        XCTAssertEqual(state.members.map(\.species), [.pikachu])
    }

    @MainActor func testChooseSelectsExistingOrReplacesInPlaceAndTransfersPosition() throws {
        let defaults = try isolatedDefaults()
        let state = PocketState(defaults: defaults)
        let point = CGPoint(x: -1000, y: 150)
        state.savedPosition = point
        state.add(.eevee)
        XCTAssertNil(state.savedPosition)
        state.savedPosition = .zero
        state.choose(.pikachu)
        XCTAssertEqual(state.savedPosition, point)
        XCTAssertEqual(state.members.map(\.species), [.pikachu, .eevee])
        state.choose(.gengar)
        XCTAssertEqual(state.members.map(\.species), [.gengar, .eevee])
        XCTAssertEqual(state.selected, .gengar)
        XCTAssertNil(state.position(for: .pikachu))
        state.setPosition(CGPoint(x: CGFloat.nan, y: 10), for: .gengar)

        let restored = PocketState(defaults: defaults)
        XCTAssertEqual(restored.savedPosition, point)
        XCTAssertEqual(restored.position(for: .eevee), .zero)
        restored.shuffle()
        XCTAssertFalse([PokemonCompanion.gengar, .eevee].contains(restored.selected))
        XCTAssertEqual(restored.savedPosition, point)
        restored.remove(.eevee)
        restored.setPosition(point, for: .eevee)
        restored.add(.eevee)
        XCTAssertNil(restored.savedPosition)
    }

    @MainActor func testRoamAllWakesEveryoneWithoutChangingSizesOrSelection() throws {
        let defaults = try isolatedDefaults()
        let state = PocketState(defaults: defaults)
        state.settings.act(.sleep)
        state.add(.reshiram)
        state.settings.place(.notch)
        state.add(.zekrom)
        state.settings.act(.auto)
        state.settings.size = 54
        state.settings.shown = false
        state.select(.reshiram)
        state.roamAll()

        let restored = PocketState(defaults: defaults)
        XCTAssertEqual(restored.selected, .reshiram)
        XCTAssertEqual(restored.members.map(\.size), [96, 96, 54])
        XCTAssertTrue(restored.members.allSatisfy { $0.shown && $0.placement == .roam && $0.activity == .walk })
    }

    @MainActor func testOnlyOneMemberCanOccupyTheNotch() throws {
        let defaults = try isolatedDefaults()
        let state = PocketState(defaults: defaults)
        state.settings.place(.notch)
        state.add(.eevee)
        XCTAssertEqual(state.members.map(\.placement), [.notch, .roam])
        state.settings.place(.notch)
        XCTAssertEqual(state.members.map(\.placement), [.stay, .notch])
        state.update(.pikachu) { $0.place(.notch) }
        let restored = PocketState(defaults: defaults)
        XCTAssertEqual(restored.members.map(\.placement), [.notch, .stay])
        XCTAssertEqual(restored.selected, .eevee)
    }
}
