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
    var didLock: () -> Void = {}
    let lockScreen = LockScreen()
    private(set) var isLocked = false
    private var sessionActive = true
    private var wakeTask: Task<Void, Never>?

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
        if !testing { readSession() }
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
        state.$lockScreenRoaming.dropFirst().removeDuplicates().sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.scheduleSync() }.store(in: &subscriptions)
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.screensDidSleepNotification).sink { [weak self] _ in
            self?.pauseForSleep()
        }.store(in: &subscriptions)
        center.publisher(for: NSWorkspace.screensDidWakeNotification).sink { [weak self] _ in
            self?.resumeAfterWake()
        }.store(in: &subscriptions)
        center.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification).sink { [weak self] _ in
            self?.reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            self?.scheduleSync()
        }.store(in: &subscriptions)
        if !testing {
            for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
                DistributedNotificationCenter.default().publisher(for: Notification.Name(name))
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] _ in self?.sessionChanged() }.store(in: &subscriptions)
            }
            for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
                center.publisher(for: name).sink { [weak self] _ in self?.sessionChanged() }.store(in: &subscriptions)
            }
            // A missed unlock must resume the desktop even with a hidden
            // party or no eligible roamers, when the render timer is stopped.
            Timer.publish(every: 1.5, tolerance: 0.2, on: .main, in: .common).autoconnect()
                .sink { [weak self] _ in
                    guard let self, !suspended, isLocked || !sessionActive || state.lockScreenRoaming else { return }
                    readSession()
                }.store(in: &subscriptions)
        }
    }

    var selected: DesktopPet? { pets.first { $0.species == state.selected } }

    // Notifications can precede the change in the session dictionary.
    private func sessionChanged() {
        readSession()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.readSession() }
    }

    // Only decorate a confirmed lock of the active, logged-in console session.
    private func readSession() {
        guard !testing else { return }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let active = session?[kCGSessionOnConsoleKey as String] as? Bool == true &&
                     session?[kCGSessionLoginDoneKey as String] as? Bool == true
        let locked = active && session?["CGSSessionScreenIsLocked"] as? Bool == true
        setSession(active: active, locked: locked)
    }

    private func pauseForSleep() {
        wakeTask?.cancel()
        suspended = true
        greetings = Greetings()
        for pet in pets { pet.suspendInput() }
        refreshTimer()
    }

    private func resumeAfterWake() {
        wakeTask?.cancel()
        // Give macOS time to restore the locked display before creating a
        // fresh layer. A second sleep cancels this pending wake.
        wakeTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            readSession()
            if isLocked && shouldDecorate {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                readSession()
            }
            suspended = false
            scheduleSync()
        }
    }

    func simulateLock(_ locked: Bool) {
        precondition(testing)
        setSession(active: true, locked: locked)
    }

    func simulateDisplaySleep(_ sleeping: Bool) {
        precondition(testing)
        if sleeping { pauseForSleep() } else { resumeAfterWake() }
    }

    private func setSession(active: Bool, locked: Bool) {
        guard active != sessionActive || locked != isLocked else { return }
        sessionActive = active
        isLocked = locked
        greetings = Greetings()
        lastTick = CACurrentMediaTime()
        if !locked { lockScreen.stop() }
        if locked || !active {
            for pet in pets { pet.suspendInput() }
            didLock()
        }
        refreshTimer()
    }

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
    private var shouldDecorate: Bool {
        LockScreen.supportedOS && state.lockScreenRoaming && state.settings.shown &&
            !reduced && pets.contains { $0.placement == .roam }
    }

    func refreshTimer(drawNow: Bool = true) {
        timer?.invalidate()
        timer = nil
        guard sessionActive, !suspended, isLocked ? shouldDecorate : (state.settings.shown || drawsPreview) else {
            lockScreen.stop()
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
        if isLocked { return lockScreen.count > 0 ? 30 : 1 }
        let config = state.settings
        if reduced { return config.shown && !config.clickThrough ? 20 : 2 }
        if pets.contains(where: { $0.needsFastUpdates }) || (config.motion == .smooth && drawsPreview) { return 60 }
        return drawsPreview ? 30 : 24
    }

    func tick() {
        let now = CACurrentMediaTime()
        guard sessionActive, !suspended else { return }
        let dt = now - lastTick
        lastTick = now
        let settings = state.settings
        if isLocked {
            guard shouldDecorate else { lockScreen.stop(); return }
            for pet in pets { pet.refreshBehavior(at: now) }
            lockScreen.update(now: now, pets: pets, renderer: renderer, motion: settings.motion,
                              greetings: state.greetingsEnabled, testing: testing)
            if let timer, abs(1 / timer.timeInterval - desiredRate) > 0.1 { refreshTimer(drawNow: false) }
            return
        }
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
