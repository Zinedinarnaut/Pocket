import XCTest
import ImageIO
@testable import Pocket

final class CatalogTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources")

    func testRosterAndSearch() {
        XCTAssertEqual(PokemonCompanion.allCases.count, 161)
        XCTAssertEqual(CompanionCatalog.search("#025"), [.pikachu])
        XCTAssertEqual(CompanionCatalog.search("RESHIRAM unova"), [.reshiram])
        XCTAssertEqual(CompanionCatalog.search("pikachu", region: "Johto"), [])
        XCTAssertEqual(CompanionCatalog.search("", collection: .eevee).count, 9)
        XCTAssertEqual(Set(CompanionCatalog.regions), Set(PokemonCompanion.allCases.map(\.metadata.region)))
    }

    func testAllSheetsAndFrameBounds() throws {
        let catalog = try SpriteAtlas.load(from: root.appendingPathComponent("atlas.json"))
        XCTAssertEqual(catalog.count, 161)
        var total = 0
        for pokemon in PokemonCompanion.allCases {
            let atlas = try XCTUnwrap(catalog[pokemon.id])
            let url = root.appendingPathComponent("Sprites/\(pokemon.id).png")
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            for behavior in CompanionBehavior.allCases {
                for direction in 0..<(behavior == .walk ? 8 : 1) {
                    let first = atlas.sample(behavior, direction: direction, elapsed: 0)
                    var visited = Set<Int>()
                    var last = first
                    // Follow each strip through one whole cycle, including still poses.
                    for tick in 0..<3600 {
                        let s = atlas.sample(behavior, direction: direction, elapsed: (Double(tick)+0.5)/60, motion: .smooth)
                        if tick > 0 && s.current != last.current {
                            XCTAssertEqual(last.next, s.current)
                            if s.current == first.current { break }
                        }
                        XCTAssertTrue(bounds.contains(s.current))
                        XCTAssertTrue(bounds.contains(s.next))
                        XCTAssertEqual(s.current.size, s.next.size)
                        XCTAssertTrue((0...1).contains(s.blend))
                        visited.insert(Int(s.current.minX))
                        last = s
                        if s.current == s.next { break }
                    }
                    XCTAssertEqual(last.next, first.current)
                    total += visited.count
                }
            }
        }
        XCTAssertEqual(total, 7747)
    }

    func testLocalScheduleAndDST() throws {
        let routines = Routines(url: root.appendingPathComponent("Routines.json"))
        XCTAssertEqual(routines.patterns.count, 161)
        for pokemon in PokemonCompanion.allCases {
            let pattern = try XCTUnwrap(routines.patterns[pokemon.id])
            XCTAssertEqual(pattern.count, 288)
            XCTAssertTrue(Set(pattern).isSubset(of: Set("wcs")))
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: "Australia/Sydney"))
        // First Sunday in October jumps an hour. 48 local hours still repeat.
        let first = try XCTUnwrap(cal.date(from: .init(year: 2026, month: 10, day: 3, hour: 19, minute: 29)))
        let last = try XCTUnwrap(cal.date(byAdding: .day, value: 2, to: first))
        XCTAssertEqual(last.timeIntervalSince(first), 47 * 3600)
        let slot = (try XCTUnwrap(cal.ordinality(of: .day, in: .era, for: first)) % 2) * 144 + 116
        for pokemon in PokemonCompanion.allCases {
            let expected = Array(try XCTUnwrap(routines.patterns[pokemon.id]))[slot]
            let before = routines.behavior(pokemon, at: first, calendar: cal)
            XCTAssertEqual(before.rawValue.first, expected)
            XCTAssertEqual(before, routines.behavior(pokemon, at: last, calendar: cal))
        }
    }

    func testActivityPlacementTransitions() {
        var options = Settings()
        options.place(.roam)
        XCTAssertEqual(options.activity, .walk)
        options.act(.sleep)
        XCTAssertEqual(options.placement, .stay)
        options.place(.follow)
        XCTAssertEqual(options.activity, .chill)
        options.act(.walk)
        XCTAssertEqual(options.placement, .roam)
        options.act(.auto)
        options.place(.notch)
        XCTAssertEqual(options.activity, .auto)
        options.act(.walk)
        XCTAssertEqual(options.placement, .notch)
        options.place(.stay)
        XCTAssertEqual(options.activity, .chill)
    }

    @MainActor func testRelaunchAndPreferences() throws {
        let domain = "Pocket.Tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let state = PocketState(defaults: defaults)
        state.toggleFavourite(.gengar)
        state.choose(.reshiram)
        state.settings.size = 129
        state.settings.motion = .smooth
        state.settings.place(.roam)
        state.savedPosition = CGPoint(x: -1000, y: 254)
        let restored = PocketState(defaults: defaults)
        XCTAssertEqual(restored.settings, state.settings)
        XCTAssertEqual(restored.savedPosition, state.savedPosition)
        restored.shuffle()
        XCTAssertNotEqual(restored.settings.species, state.settings.species)
        restored.toggleFavourite(.gengar)
        XCTAssertTrue(restored.settings.favourites.isEmpty)
    }
}
