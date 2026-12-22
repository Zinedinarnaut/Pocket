import SwiftUI

struct PartyStrip: View {
    @ObservedObject var state: PocketState

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                Text("Party").font(.system(size: 14, weight: .semibold, design: .rounded))
                Text("\(state.members.count)/\(PocketState.limit)")
                    .monospacedDigit().foregroundStyle(Theme.subtle)
                Spacer()
                if state.members.count > 1 {
                    Button("Remove") { state.remove(state.selected) }
                        .foregroundStyle(Theme.subtle)
                        .help("Remove \(state.selected.name) from the party")
                    Divider().frame(height: 12).padding(.horizontal, 4)
                    Button { state.roamAll() } label: {
                        Label("Roam all", systemImage: "figure.walk")
                    }
                    .help("Set everyone to Walk and Roam")
                    .foregroundStyle(Theme.accent)
                } else {
                    Button("Add Pokémon") { openPicker() }
                        .foregroundStyle(Theme.accent)
                }
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .frame(height: 18)
            HStack(spacing: 8) {
                ForEach(state.members, id: \.species) { member in
                    slot(member.species)
                }
                ForEach(state.members.count..<PocketState.limit, id: \.self) { _ in
                    Button { openPicker() } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.subtle)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .overlay {
                                RoundedRectangle(cornerRadius: 11)
                                    .strokeBorder(.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            }
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Add Pokémon")
                    .help("Add a Pokémon to roam alongside \(state.selected.name)")
                }
            }
        }
    }

    private func openPicker() {
        state.adding = true
        state.browsing = true
    }

    private func slot(_ pokemon: PokemonCompanion) -> some View {
        let active = state.selected == pokemon
        let shape = RoundedRectangle(cornerRadius: 11)
        return Button { state.select(pokemon) } label: {
            ZStack {
                shape.fill(active ? Theme.accent.opacity(0.13) : Color.white.opacity(0.055))
                if let image = SpriteAtlas.thumbnail(pokemon) {
                    Image(decorative: image, scale: 1)
                        .resizable().interpolation(.none).scaledToFit().frame(width: 40, height: 39)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 48)
            .overlay(shape.strokeBorder(active ? Theme.accent : Theme.border, lineWidth: active ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Edit \(pokemon.name)")
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .help("Edit \(pokemon.name)")
        .contextMenu {
            Button("Swap \(pokemon.name)…") {
                state.select(pokemon)
                state.browsing = true
            }
            if state.members.count > 1 {
                Button("Remove \(pokemon.name)") { state.remove(pokemon) }
            }
        }
    }
}
