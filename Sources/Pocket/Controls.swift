import AppKit
import SwiftUI

enum Theme {
    static let surface = Color(red: 0.105, green: 0.106, blue: 0.139)
    static let text = Color(red: 0.97, green: 0.97, blue: 0.99)
    static let subtle = Color(red: 0.67, green: 0.67, blue: 0.74)
    static let accent = Color(red: 1, green: 0.823, blue: 0.34)
    static let pink = Color(red: 1, green: 0.395, blue: 0.517)
    static let border = Color.white.opacity(0.09)
    static let width: CGFloat = 392
    static let height: CGFloat = 640

    static let mark: NSImage = {
        let image = Bundle.main.url(forResource: "MenuIcon", withExtension: "pdf")
            .flatMap { NSImage(contentsOf: $0) } ?? NSImage()
        image.isTemplate = true
        return image
    }()
}

private struct MetalPreview: NSViewRepresentable {
    let sprite: SpriteView
    func makeNSView(context: Context) -> SpriteView { sprite }
    func updateNSView(_ view: SpriteView, context: Context) {}
}

struct Controls: View {
    @ObservedObject var state: PocketState
    let preview: SpriteView

    var body: some View {
        Group {
            if state.browsing {
                Library(state: state)
            } else {
                home
            }
        }
        .frame(width: Theme.width, height: Theme.height)
        .background(Theme.surface)
        .foregroundStyle(Theme.text)
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .buttonStyle(.plain)
        .tint(Theme.accent)
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(0.15), lineWidth: 1).allowsHitTesting(false)
        }
    }

    private var home: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: 0) {
                identity.frame(height: 80)
                rule
                PartyStrip(state: state)
                    .padding(.top, 14)
                choiceGroup("Activity", hint: activityHint,
                            items: Activity.allCases, selection: state.settings.activity, title: \.title, icon: \.symbol) {
                    state.settings.act($0)
                }
                .padding(.top, 15)
                choiceGroup("Position", hint: placementHint,
                            items: Placement.allCases, selection: state.settings.placement, title: \.title, icon: \.symbol) {
                    state.settings.place($0)
                }
                .padding(.top, 18)
                Spacer(minLength: 6)
                rule
                sizeControl.frame(height: 60)
            }
            .padding(.horizontal, 20)
        }
    }

    private var rule: some View {
        Rectangle().fill(Theme.border).frame(height: 1)
    }

    private var header: some View {
        ZStack(alignment: .top) {
            MetalPreview(sprite: preview)
                .frame(width: Theme.width, height: 220)
                .allowsHitTesting(false)
            previewButtons
            HStack(spacing: 8) {
                Image(nsImage: Theme.mark).resizable().frame(width: 21, height: 21)
                Text("Pocket").font(.system(size: 17, weight: .bold, design: .rounded))
                Spacer()
                Button { state.settings.shown.toggle() } label: {
                    heroIcon(state.settings.shown ? "eye.fill" : "eye.slash.fill")
                }.help(state.settings.shown ? "Hide party" : "Show party")
                    .accessibilityLabel(state.settings.shown ? "Hide party" : "Show party")
                Menu {
                    Picker("Preview sky", selection: $state.settings.scene) {
                        ForEach(Landscape.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.pickerStyle(.menu)
                    Picker("Animation", selection: $state.settings.motion) {
                        ForEach(CompanionMotion.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.menu)
                    Divider()
                    Toggle("Greet nearby Pokémon", isOn: $state.greetingsEnabled)
                    Toggle("Click through all Pokémon", isOn: $state.settings.clickThrough)
                    if LockScreen.supportedOS {
                        Toggle("Roam on Lock Screen (Experimental)", isOn: $state.lockScreenRoaming)
                    }
                    Button("Reset \(state.selected.name)’s position") { state.resetPosition() }
                    Divider()
                    Button("Artwork & credits…") { state.showCredits() }
                    Button("Quit Pocket") { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: { Image(systemName: "gearshape.fill") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .tint(.white)
                .fixedSize()
                .frame(width: 32, height: 32)
                .background(.black.opacity(0.28), in: Circle())
                .help("Pocket settings")
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
            .padding(.leading, 19).padding(.trailing, 14).padding(.top, 14)
            if !state.settings.shown {
                Button { state.settings.shown = true } label: {
                    Label("Show on desktop", systemImage: "eye.slash")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.black.opacity(0.68), in: Capsule())
                }.padding(.top, 180)
            }
        }
        .frame(height: 220)
    }

    private var previewButtons: some View {
        let centers = SpriteView.partyCenters(count: state.members.count)
        return HStack(spacing: 0) {
            ForEach(Array(state.members.enumerated()), id: \.element.species) { index, member in
                let left = index == 0 ? 0 : (centers[index - 1] + centers[index]) / 2
                let right = index + 1 == centers.count ? 1 : (centers[index] + centers[index + 1]) / 2
                Button {
                    state.select(member.species)
                    state.didPet()
                } label: {
                    Color.clear.frame(width: (right - left) * Theme.width).contentShape(Rectangle())
                }
                .accessibilityLabel("Pet \(member.species.name)")
                .help("Click to pet \(member.species.name)")
            }
        }
    }

    private func heroIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .medium))
            .frame(width: 32, height: 32).background(.black.opacity(0.28), in: Circle())
            .contentShape(Circle())
    }

    private var identity: some View {
        let who = state.settings.species
        let liked = state.settings.favourites.contains(who)
        return HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(who.name).font(.system(size: 24, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.66)
                    Button { state.toggleFavourite(who) } label: {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(liked ? Theme.pink : Theme.subtle)
                            .frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .help(liked ? "Remove from favourites" : "Add to favourites")
                }
                HStack(spacing: 7) {
                    Text("#\(who.number)").monospacedDigit()
                    Circle().frame(width: 3, height: 3)
                    Text(who.metadata.region)
                }.font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.subtle)
            }
            Spacer(minLength: 0)
            Button { state.shuffle() } label: {
                Image(systemName: "shuffle").font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36).background(.white.opacity(0.075), in: Circle())
            }.help("Surprise me")
            Button {
                state.adding = false
                state.browsing = true
            } label: {
                Label("Swap", systemImage: "arrow.triangle.2.circlepath")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.surface)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(Theme.accent, in: Capsule())
            }.fixedSize().help("Choose a replacement for \(who.name)")
        }
    }

    private var activityHint: String? {
        if let partner = state.greetingPartner { return "Greeting \(partner.name)" }
        return state.settings.activity == .auto ? state.mood.verb : nil
    }

    private var placementHint: String {
        switch state.settings.placement {
        case .notch: return "Next to the camera"
        case .follow: return "Near your pointer"
        case .roam: return state.settings.activity == .auto && state.mood != .walk
            ? "Roams during Walk" : "Across the screen"
        case .stay: return state.settings.clickThrough ? "Click-through on" : "Drag to move"
        }
    }

    private func choiceGroup<Item: Identifiable & Equatable>(
        _ label: String, hint: String?, items: [Item], selection: Item,
        title: KeyPath<Item, String>, icon: KeyPath<Item, String>, choose: @escaping (Item) -> Void
    ) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(label).font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
                if let hint {
                    Text(hint).font(.system(size: 12)).foregroundStyle(Theme.subtle)
                }
            }
            HStack(spacing: 2) {
                ForEach(items) { item in
                    let selected = item == selection
                    Button { choose(item) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item[keyPath: icon]).font(.system(size: 13, weight: .semibold))
                            Text(item[keyPath: title]).font(.system(size: 13, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(selected ? Theme.accent : Theme.subtle)
                        .frame(maxWidth: .infinity).frame(height: 33)
                        .background(selected ? Theme.accent.opacity(0.145) : .clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
            .padding(3)
            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border, lineWidth: 0.6))
        }
    }

    private var sizeControl: some View {
        let locked = state.settings.placement == .notch
        return HStack(spacing: 16) {
            Text("Size").font(.system(size: 14, weight: .semibold, design: .rounded))
            if locked {
                Spacer()
                Text("Fits the menu bar").foregroundStyle(Theme.subtle)
            } else {
                Slider(value: Binding(get: { state.settings.size }, set: { state.settings.size = $0.rounded() }),
                       in: Settings.sizes)
                    .accessibilityLabel("Companion size")
                Text("\(Int(state.settings.size)) pt")
                    .monospacedDigit().foregroundStyle(Theme.subtle)
                    .frame(width: 46, alignment: .trailing)
            }
        }
    }
}
