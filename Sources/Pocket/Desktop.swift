import AppKit
import Combine
import QuartzCore

/// One clock, command queue and menu preview for the entire party. Changing the
/// selection must not restart any of the other companions' routes or animations.
@MainActor
final class Desktop {
    let preview: SpriteView
    let state: PocketState
    let testing: Bool
    let renderer: MetalRenderer
    private(set) var pets: [DesktopPet] = []
    var showControls: () -> Void = {}

    private var timer: Timer?
    private var subscriptions = Set<AnyCancellable>()
    private var lastTick = 0.0
    private var suspended = false
    private var previewActive = false
    private var greetings = Greetings()
    private var needsSync = false
    private var reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    init(renderer: MetalRenderer, state: PocketState, testing: Bool) throws {
        self.renderer = renderer
        self.state = state
        self.testing = testing
        preview = SpriteView(renderer: renderer, frame: CGRect(x: 0, y: 0, width: Theme.width, height: 220))
        try sync()
        state.didPet = { [weak self] in self?.selected?.react() }
        state.resetPosition = { [weak self] in self?.selected?.reset() }
        state.$members.dropFirst().removeDuplicates().sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &subscriptions)
        state.$selected.dropFirst().removeDuplicates().sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &subscriptions)
        state.$browsing.dropFirst().removeDuplicates().sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &subscriptions)
        state.$greetingsEnabled.dropFirst().removeDuplicates().sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.scheduleSync() }.store(in: &subscriptions)
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.screensDidSleepNotification).sink { [weak self] _ in
            self?.suspended = true
            self?.greetings = Greetings()
            self?.refreshTimer()
        }.store(in: &subscriptions)
        center.publisher(for: NSWorkspace.screensDidWakeNotification).sink { [weak self] _ in
            self?.suspended = false
            self?.scheduleSync()
        }.store(in: &subscriptions)
        center.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification).sink { [weak self] _ in
            self?.reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            self?.scheduleSync()
        }.store(in: &subscriptions)
    }

    var selected: DesktopPet? { pets.first { $0.species == state.selected } }

    // Coalesce changes to the roster, selection and picker from the same action.
    private func scheduleSync() {
        guard !needsSync else { return }
        needsSync = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            needsSync = false
            do { try sync() }
            catch { NSApp.presentError(error) }
        }
    }

    private func sync() throws {
        let existing = Dictionary(uniqueKeysWithValues: pets.map { ($0.species, $0) })
        let members = state.members
        let updated = try members.map { config in
            if let pet = existing[config.species] { return pet }
            return try DesktopPet(desktop: self, species: config.species)
        }
        for old in pets where !updated.contains(where: { $0 === old }) { old.close() }
        pets = updated
        for (pet, config) in zip(pets, members) {
            pet.configure(config, neighbours: neighbours(of: pet))
        }
        preview.invalidateFrame()
        refreshTimer()
    }

    private func neighbours(of pet: DesktopPet) -> [Spacing.Neighbour] {
        pets.compactMap { $0 === pet ? nil : $0.neighbour }
    }

    func setPreview(active: Bool) {
        previewActive = active
        preview.invalidateFrame()
        refreshTimer()
    }

    func savePosition() {
        for pet in pets { pet.savePosition() }
    }

    // The SwiftUI preview can still be reattaching when the picker closes.
    // Keep ticking while the controls are open, even with a hidden party.
    private var drawsPreview: Bool { previewActive && !state.browsing }

    func refreshTimer(drawNow: Bool = true) {
        timer?.invalidate()
        timer = nil
        guard !suspended, state.settings.shown || drawsPreview else {
            greetings = Greetings()
            return
        }
        let next = Timer(timeInterval: 1 / desiredRate, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        next.tolerance = next.timeInterval * 0.12
        RunLoop.main.add(next, forMode: .common)
        timer = next
        if drawNow { tick() }
    }

    private var desiredRate: Double {
        let config = state.settings
        if reduced { return config.shown && !config.clickThrough ? 20 : 2 }
        if pets.contains(where: { $0.needsFastUpdates }) || (config.motion == .smooth && drawsPreview) { return 60 }
        return drawsPreview ? 30 : 24
    }

    func tick() {
        let now = CACurrentMediaTime()
        let dt = now - lastTick
        lastTick = now
        let settings = state.settings
        let track = settings.shown && (!settings.clickThrough || pets.contains { $0.placement == .follow })
        let pointer = track ? NSEvent.mouseLocation : .zero
        let showPreview = drawsPreview
        for pet in pets { pet.refreshBehavior(at: now) }
        let canGreet = settings.shown && state.greetingsEnabled && !reduced && pets.count > 1
        let participants = canGreet ? pets.compactMap { $0.greetingMember(at: now) } : []
        let poses = greetings.update(at: now, members: participants)
        for pet in pets {
            pet.tick(now: now, dt: dt, reduced: reduced, pointer: pointer,
                     neighbours: neighbours(of: pet), greeting: poses[pet.species])
        }
        if showPreview, let selected {
            if state.mood != selected.mood { state.mood = selected.mood }
            let partner = poses[selected.species]?.partner
            if state.greetingPartner != partner { state.greetingPartner = partner }
            // Turn a group towards the middle of the portrait. Desktop sprites
            // still face the actual direction of travel on all eight headings.
            let poses = pets.enumerated().map { index, pet in
                let side = index * 2 - (pets.count - 1)
                return pet.previewPose(at: now, facing: pets.count == 1 ? nil : (side < 0 ? 1 : side > 0 ? 7 : 0))
            }
            preview.renderParty(poses, selected: selected.species, scene: settings.scene, reduced: reduced)
        }
        if let timer, abs(1 / timer.timeInterval - desiredRate) > 0.1 { refreshTimer(drawNow: false) }
    }
}
