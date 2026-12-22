import Foundation

enum CompanionCollection: String, CaseIterable, Identifiable, Sendable {
  case all, legends, starters, eevee, friends
  var id: String { rawValue }
  var title: String {
    switch self {
    case .all: "All companions"
    case .legends: "Legendary & mythical"
    case .starters: "Starters & evolutions"
    case .eevee: "Eevee & evolutions"
    case .friends: "More favourites"
    }
  }
}

enum CompanionBehavior: String, CaseIterable, Codable, Identifiable, Sendable {
  case walk, chill, sleep
  var id: String { rawValue }
  var title: String { rawValue.capitalized }
  var verb: String {
    switch self { case .walk: "Taking a stroll"; case .chill: "Hanging out"; case .sleep: "Taking a nap" }
  }
  var symbol: String {
    switch self { case .walk: "figure.walk"; case .chill: "leaf"; case .sleep: "moon.zzz" }
  }
}

enum CompanionMotion: String, CaseIterable, Codable, Identifiable, Sendable {
  case smooth, pixel
  var id: String { rawValue }
  var title: String { self == .smooth ? "Soft motion" : "Pixel steps" }
}

enum CompanionCatalog {
  static let regions = ["Kanto", "Johto", "Hoenn", "Sinnoh", "Unova", "Kalos", "Alola", "Galar", "Paldea"]

  static func search(_ query: String, collection: CompanionCollection = .all, region: String? = nil) -> [PokemonCompanion] {
    let tokens = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
      .split(whereSeparator: { $0.isWhitespace }).map(String.init)
    return PokemonCompanion.allCases.filter { pokemon in
      guard collection == .all || pokemon.metadata.collection == collection,
        region == nil || pokemon.metadata.region == region else { return false }
      let searchable = "\(pokemon.name) \(pokemon.rawValue) \(pokemon.number) \(pokemon.metadata.dex) \(pokemon.metadata.region) \(pokemon.metadata.collection.title)"
        .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
      return tokens.allSatisfy { searchable.contains($0.replacingOccurrences(of: "#", with: "")) }
    }
  }
}
