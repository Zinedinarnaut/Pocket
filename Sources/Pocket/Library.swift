import SwiftUI

struct Library: View {
    @ObservedObject var state: PocketState
    @State private var query = ""
    @State private var region: String?
    @State private var collection: CompanionCollection = .all
    @State private var favouritesOnly = false
    @FocusState private var searching: Bool

    private var matches: [PokemonCompanion] {
        let results = CompanionCatalog.search(query, collection: collection, region: region)
        let occupied = Set(state.members.map(\.species))
        let favourites = state.settings.favourites
        return results.filter { (!state.adding || !occupied.contains($0)) && (!favouritesOnly || favourites.contains($0)) }
    }

    private func pick(_ pokemon: PokemonCompanion) {
        if state.adding { state.add(pokemon) }
        else { state.choose(pokemon) }
    }

    var body: some View {
        let list = matches
        VStack(spacing: 0) {
            VStack(spacing: 13) {
                HStack(spacing: 10) {
                    Button { state.browsing = false } label: {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .bold))
                            .frame(width: 30, height: 30).background(.white.opacity(0.08), in: Circle())
                    }.help("Back to \(state.settings.species.name)")
                    Text(state.adding ? "Add Pokémon" : "Swap \(state.selected.name)")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.72)
                    Text("\(list.count)").monospacedDigit().foregroundStyle(Theme.subtle)
                    Spacer()
                    Button { favouritesOnly.toggle() } label: {
                        Image(systemName: favouritesOnly ? "heart.fill" : "heart")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(favouritesOnly ? Theme.pink : Theme.subtle)
                            .frame(width: 31, height: 31)
                            .background((favouritesOnly ? Theme.pink : .white).opacity(0.08), in: Circle())
                    }
                    .help(favouritesOnly ? "Show all Pokémon" : "Show favourites")
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.subtle)
                    TextField("Name, number or region", text: $query)
                        .textFieldStyle(.plain).focused($searching)
                        .onSubmit { if let first = matches.first { pick(first) } }
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.subtle)
                        }
                    }
                }
                .padding(.horizontal, 12).frame(height: 36)
                .background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.border, lineWidth: 1))
                HStack(spacing: 9) {
                    filter(collection == .all ? "All collections" : collection.title) {
                        ForEach(CompanionCollection.allCases) { group in
                            Button(group.title) { collection = group }
                        }
                    }
                    filter(region ?? "All regions") {
                        Button("All regions") { region = nil }
                        ForEach(CompanionCatalog.regions, id: \.self) { item in
                            Button(item) { region = item }
                        }
                    }.frame(width: 143)
                }
            }
            .padding(.horizontal, 18).padding(.top, 19).padding(.bottom, 14)
            if list.isEmpty {
                Spacer()
                let emptyHearts = favouritesOnly && state.settings.favourites.isEmpty
                Image(systemName: emptyHearts ? "heart" : "magnifyingglass")
                    .font(.system(size: 28)).foregroundStyle(Theme.subtle).padding(.bottom, 12)
                Text(emptyHearts ? "No favourites yet" : "No matching Pokémon")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                if emptyHearts {
                    Text("Use the heart beside a Pokémon’s name.")
                        .foregroundStyle(Theme.subtle).padding(.top, 5)
                } else if state.adding {
                    Text("Pokémon already in your party are hidden.")
                        .foregroundStyle(Theme.subtle).padding(.top, 5)
                }
                Button("Show all Pokémon") {
                    query = ""
                    favouritesOnly = false
                    region = nil
                    collection = .all
                }.foregroundStyle(Theme.accent).padding(.top, 13)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(list) { pokemon in tile(pokemon) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 18)
                }
                .id([query, region ?? "", collection.rawValue, String(favouritesOnly)])
            }
        }
        .onAppear { searching = true }
    }

    private func filter<Content: View>(_ text: String, @ViewBuilder menu: () -> Content) -> some View {
        Menu(content: menu) {
            HStack {
                Text(text).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .padding(.horizontal, 11).frame(height: 31)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
    }

    private func tile(_ pokemon: PokemonCompanion) -> some View {
        let selected = state.settings.species == pokemon
        let liked = state.settings.favourites.contains(pokemon)
        let inParty = state.members.contains { $0.species == pokemon }
        return Button { pick(pokemon) } label: {
            VStack(spacing: 4) {
                HStack {
                    Text("#\(pokemon.number)").font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(selected ? Theme.accent : Theme.subtle)
                    Spacer()
                    if inParty {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(Theme.accent)
                    }
                    if liked {
                        Image(systemName: "heart.fill").font(.system(size: 10)).foregroundStyle(Theme.pink)
                    }
                }
                if let image = SpriteAtlas.thumbnail(pokemon) {
                    Image(decorative: image, scale: 1)
                        .resizable().interpolation(.none).scaledToFit().frame(width: 48, height: 47)
                }
                Text(pokemon.name).lineLimit(1).minimumScaleFactor(0.72)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(selected ? Theme.accent : Theme.text)
            }
            .padding(.horizontal, 7).frame(maxWidth: .infinity).frame(height: 98)
            .background(selected ? Theme.accent.opacity(0.12) : Color.white.opacity(0.052),
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Theme.accent : Theme.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .contextMenu {
            if !inParty && state.members.count < PocketState.limit {
                Button("Add to party") { state.add(pokemon) }
            }
            Button(liked ? "Remove from favourites" : "Add to favourites") { state.toggleFavourite(pokemon) }
        }
        .accessibilityLabel(pokemon.name)
        .help("\(pokemon.name) · \(pokemon.metadata.region)\nArtwork by \(pokemon.metadata.authors.joined(separator: ", "))")
    }
}
