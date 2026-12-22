import AppKit
import Combine

enum Activity: String, CaseIterable, Identifiable, Codable {
    case auto, walk, chill, sleep

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String { CompanionBehavior(rawValue: rawValue)?.symbol ?? "sparkles" }
}

enum Landscape: Int, CaseIterable, Codable {
    case sunset, moonlight, daylight

    var title: String {
        switch self {
        case .sunset: "Sunset"
        case .moonlight: "Moonlight"
        case .daylight: "Daylight"
        }
    }
}

/// CanvasWall's two-day, species-specific routines, with ten-minute slots.
/// Use local clock components so they stay aligned through DST and travel.
struct Routines {
    let patterns: [String: String]

    init(url: URL?) {
        if let url, let data = try? Data(contentsOf: url),
           let rows = try? JSONDecoder().decode([String: String].self, from: data) {
            patterns = rows
        } else {
            patterns = [:]
        }
    }

    static let shared = Routines(url: Bundle.main.url(forResource: "Routines", withExtension: "json"))

    func behavior(_ species: PokemonCompanion, at date: Date, calendar: Calendar = .autoupdatingCurrent) -> CompanionBehavior {
        guard let line = patterns[species.id], line.utf8.count == 288 else { return .chill }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let day = (calendar.ordinality(of: .day, in: .era, for: date) ?? 0) % 2
        let index = abs(day) * 144 + (parts.hour ?? 0) * 6 + (parts.minute ?? 0) / 10
        switch line.utf8[line.utf8.index(line.utf8.startIndex, offsetBy: index)] {
        case UInt8(ascii: "w"): return .walk
        case UInt8(ascii: "s"): return .sleep
        default: return .chill
        }
    }
}

extension Placement: Codable {}

struct Settings: Codable, Equatable {
    var species: PokemonCompanion = .pikachu
    var activity: Activity = .chill
    var placement: Placement = .stay
    var size: Double = 96
    var shown = true
    var clickThrough = false
    var motion: CompanionMotion = .pixel
    var scene: Landscape = .sunset
    var favourites: Set<PokemonCompanion> = []

    static let sizes: ClosedRange<Double> = 44...168

    // Moving is an explicit choice. Don't silently leave a sleeping sprite
    // behind when the user asks it to start walking or following.
    mutating func place(_ newValue: Placement) {
        placement = newValue
        shown = true
        switch newValue {
        case .roam:
            if activity != .auto { activity = .walk }
        case .follow:
            if activity != .auto { activity = .chill }
        case .stay, .notch:
            if activity == .walk { activity = .chill }
        }
    }

    mutating func act(_ newValue: Activity) {
        activity = newValue
        if newValue == .chill || newValue == .sleep {
            if placement == .roam || (newValue == .sleep && placement == .follow) { placement = .stay }
        }
        if newValue == .walk && placement != .notch { placement = .roam }
    }

    func behavior(at date: Date) -> CompanionBehavior {
        CompanionBehavior(rawValue: activity.rawValue) ?? Routines.shared.behavior(species, at: date)
    }
}

@MainActor
final class PocketState: ObservableObject {
    nonisolated static let limit = 6

    /// Save positions and the matching roster together, including on replacement.
    private struct Party: Codable {
        static let key = "party.v2"
        var members: [Settings]
        var selected: PokemonCompanion
        var positions: [String: CGPoint]
    }

    private let defaults: UserDefaults
    private var positions: [String: CGPoint]
    @Published private(set) var members: [Settings]
    @Published private(set) var selected: PokemonCompanion

    var settings: Settings {
        get { members.first { $0.species == selected } ?? members[0] }
        set { update(selected) { $0 = newValue } }
    }
    @Published var mood: CompanionBehavior = .chill
    @Published var greetingPartner: PokemonCompanion?
    @Published var greetingsEnabled: Bool {
        didSet { defaults.set(greetingsEnabled, forKey: "greetingsEnabled") }
    }
    @Published var lockScreenRoaming: Bool {
        didSet { defaults.set(lockScreenRoaming, forKey: "lockScreenRoaming") }
    }
    @Published var adding = false
    @Published var browsing = false {
        didSet { if !browsing && adding { adding = false } }
    }
    var didPet: () -> Void = {}
    var resetPosition: () -> Void = {}

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        greetingsEnabled = defaults.object(forKey: "greetingsEnabled") as? Bool ?? true
        lockScreenRoaming = defaults.bool(forKey: "lockScreenRoaming")
        let decoder = JSONDecoder()
        if let data = defaults.data(forKey: Party.key),
           let party = try? decoder.decode(Party.self, from: data), !party.members.isEmpty {
            var seen = Set<PokemonCompanion>()
            let roster = Array(party.members.filter { seen.insert($0.species).inserted }.prefix(Self.limit))
            let active = roster.first { $0.species == party.selected } ?? roster[0]
            members = Self.synchronized(roster, using: active)
            selected = active.species
            positions = party.positions.filter { key, point in
                point.x.isFinite && point.y.isFinite && roster.contains { $0.species.id == key }
            }
        } else {
            // Upgrade the existing companion alone. Keep the old keys intact for rollback.
            let legacy = defaults.data(forKey: "settings.v1").flatMap { try? decoder.decode(Settings.self, from: $0) }
            let point = defaults.data(forKey: "position").flatMap { try? decoder.decode(CGPoint.self, from: $0) }
            let active = legacy ?? Settings()
            members = Self.synchronized([active], using: active)
            selected = active.species
            positions = point.map { [active.species.id: $0] } ?? [:]
            if defaults.object(forKey: Party.key) == nil && (legacy != nil || point != nil) { persist() }
        }
        mood = settings.behavior(at: Date())
    }

    private func persist() {
        let party = Party(members: members, selected: selected, positions: positions)
        if let data = try? JSONEncoder().encode(party) { defaults.set(data, forKey: Party.key) }
    }

    /// Copy only party-wide preferences. Size, activity and placement stay individual.
    private static func synchronized(_ roster: [Settings], using source: Settings) -> [Settings] {
        var notch = source.placement == .notch ? source.species : nil
        return roster.map { original in
            var member = original
            if member.placement == .notch {
                if let notch, notch != member.species { member.place(.stay) }
                else { notch = member.species }
            }
            member.size = member.size.isFinite
                ? min(Settings.sizes.upperBound, max(Settings.sizes.lowerBound, member.size)) : Settings().size
            member.shown = source.shown
            member.clickThrough = source.clickThrough
            member.motion = source.motion
            member.scene = source.scene
            member.favourites = source.favourites
            return member
        }
    }

    private func commit(_ roster: [Settings], selecting pokemon: PokemonCompanion) {
        guard let active = roster.first(where: { $0.species == pokemon }) else { return }
        let refreshMood = selected != pokemon || settings.activity != active.activity
        if roster != members { members = roster }
        if selected != pokemon { selected = pokemon }
        if refreshMood { mood = active.behavior(at: Date()) }
        persist()
    }

    var savedPosition: CGPoint? {
        get { position(for: selected) }
        set { setPosition(newValue, for: selected) }
    }

    func position(for pokemon: PokemonCompanion) -> CGPoint? { positions[pokemon.id] }

    func setPosition(_ point: CGPoint?, for pokemon: PokemonCompanion) {
        guard positions[pokemon.id] != point, members.contains(where: { $0.species == pokemon }) else { return }
        if let point, !point.x.isFinite || !point.y.isFinite { return }
        positions[pokemon.id] = point
        persist()
    }

    func select(_ pokemon: PokemonCompanion) {
        guard members.contains(where: { $0.species == pokemon }) else { return }
        if selected != pokemon { commit(members, selecting: pokemon) }
        browsing = false
    }

    func add(_ pokemon: PokemonCompanion) {
        guard members.count < Self.limit, !members.contains(where: { $0.species == pokemon }) else { return }
        var member = settings
        member.species = pokemon
        member.activity = .walk
        member.place(.roam)
        commit(Self.synchronized(members + [member], using: member), selecting: pokemon)
        browsing = false
    }

    func roamAll() {
        var roster = members
        for index in roster.indices {
            roster[index].activity = .walk
            roster[index].place(.roam)
        }
        commit(roster, selecting: selected)
    }

    func remove(_ pokemon: PokemonCompanion) {
        guard members.count > 1, let index = members.firstIndex(where: { $0.species == pokemon }) else { return }
        var roster = members
        roster.remove(at: index)
        positions[pokemon.id] = nil
        let next = selected == pokemon ? roster[min(index, roster.count - 1)].species : selected
        commit(roster, selecting: next)
    }

    func update(_ pokemon: PokemonCompanion, _ change: (inout Settings) -> Void) {
        guard let index = members.firstIndex(where: { $0.species == pokemon }) else { return }
        var member = members[index]
        change(&member)
        guard member != members[index] else { return }
        if member.species != pokemon {
            if members.contains(where: { $0.species == member.species }) {
                if selected == pokemon { select(member.species) }
                return
            }
            positions[member.species.id] = positions.removeValue(forKey: pokemon.id)
        }
        var roster = members
        roster[index] = member
        commit(Self.synchronized(roster, using: member), selecting: selected == pokemon ? member.species : selected)
    }

    func choose(_ pokemon: PokemonCompanion) {
        if members.contains(where: { $0.species == pokemon }) { select(pokemon); return }
        update(selected) { $0.species = pokemon }
        browsing = false
    }

    func shuffle() {
        let occupied = Set(members.map(\.species))
        if let next = PokemonCompanion.allCases.filter({ !occupied.contains($0) }).randomElement() {
            choose(next)
        }
    }

    func toggleFavourite(_ pokemon: PokemonCompanion) {
        if settings.favourites.contains(pokemon) {
            settings.favourites.remove(pokemon)
        } else {
            settings.favourites.insert(pokemon)
        }
    }

    func showCredits() {
        if let url = Bundle.main.url(forResource: "companion-credits", withExtension: "txt") {
            NSWorkspace.shared.open(url)
        }
    }
}
