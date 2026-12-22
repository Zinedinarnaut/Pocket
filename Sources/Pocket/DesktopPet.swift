import AppKit
import QuartzCore

private final class FloatingPet: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // A normal borderless window is confined to the area below the menu bar.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

/// Each companion owns one small transparent surface and one resident sprite
/// sheet. An encounter temporarily holds the route without changing placement.
@MainActor
final class DesktopPet {
    private unowned let desktop: Desktop
    private let pet: FloatingPet
    let sheet: SpriteSheet
    let sprite: SpriteView
    var species: PokemonCompanion { sheet.pokemon }
    private var state: PocketState { desktop.state }
    private var current = DesktopMotion(position: .zero)
    private var start = CACurrentMediaTime() - Double.random(in: 0...0.8)
    private var tap = -10.0
    private var lastMoodCheck = 0.0
    private var mouseDown: (pointer: CGPoint, origin: CGPoint)?
    private var dragging = false
    private var menuTracking = false
    private var size: CGFloat = 0
    private var baseline: CGFloat = 0
    private var homeScreen: NSScreen?
    private var footBounds = CGRect.zero
    private var config: Settings?
    private var resting: CompanionBehavior = .chill
    private(set) var mood: CompanionBehavior = .chill
    private var moving = false
    private var transitionNear = false
    private var greeting: GreetingPose?
    var isGreeting: Bool { greeting != nil }

    init(desktop: Desktop, species: PokemonCompanion) throws {
        self.desktop = desktop
        sheet = try desktop.renderer.sheet(species)
        sprite = SpriteView(renderer: desktop.renderer)
        pet = FloatingPet(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        pet.title = "Pocket · \(species.name)"
        if desktop.testing { pet.alphaValue = 0 }
        pet.isOpaque = false
        pet.hasShadow = false
        pet.backgroundColor = .clear
        pet.level = .floating
        pet.hidesOnDeactivate = false
        pet.ignoresMouseEvents = true
        pet.isMovable = false
        pet.isReleasedWhenClosed = false
        pet.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        pet.contentView = sprite
        sprite.down = { [weak self] point in
            guard let self else { return }
            mouseDown = (point, current.position)
        }
        sprite.doubleClick = { [weak self] in self?.openControls() }
        sprite.drag = { [weak self] point in self?.drag(to: point) }
        sprite.up = { [weak self] in self?.drop() }
        sprite.rightClick = { [weak self] event in self?.contextMenu(event) }
    }

    var position: CGPoint { current.position }
    var placement: Placement { config?.placement ?? .stay }
    var lockMember: LockRoaming.Member? {
        guard config?.shown == true, placement == .roam, resting == .walk,
              let homeScreen, size > 0 else { return nil }
        return .init(species: species, screen: homeScreen.frame, position: position, size: size)
    }

    var neighbour: Spacing.Neighbour? {
        guard size > 0, placement != .notch else { return nil }
        return .init(foot: position, size: size)
    }

    var needsFastUpdates: Bool {
        CACurrentMediaTime() - tap < 1.06 || (pet.isVisible && (moving || transitionNear || isGreeting))
    }

    func close() {
        greeting = nil
        pet.orderOut(nil)
        pet.close()
    }

    func suspendInput() {
        // A mouse-up might never arrive if the Mac locks during a drag.
        mouseDown = nil
        dragging = false
        greeting = nil
        pet.ignoresMouseEvents = true
    }

    private func screen(for point: CGPoint?) -> NSScreen? {
        if let point, let result = NSScreen.screens.first(where: { $0.frame.contains(point) }) { return result }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func updateBounds(_ screen: NSScreen) {
        homeScreen = screen
        let f = screen.visibleFrame
        footBounds = CGRect(x: f.minX + size * 0.5 + 2, y: f.minY + baseline,
                            width: max(1, f.width - size - 4), height: max(1, f.height - size - baseline - 2))
    }

    func configure(_ settings: Settings, neighbours: [Spacing.Neighbour], reset: Bool = false) {
        let first = config == nil
        let leavingNotch = placement == .notch && settings.placement != .notch
        let restore = first || leavingNotch || reset || homeScreen.map { !NSScreen.screens.contains($0) } == true
        if !restore && settings.placement != placement {
            state.setPosition(current.position, for: species)
        }
        let point = restore ? state.position(for: species) : current.position
        guard let screen = screen(for: point) else { return }
        if settings.activity != config?.activity {
            if !first { start = CACurrentMediaTime() }
            tap = -10
            lastMoodCheck = 0
        }
        config = settings
        if !settings.shown { greeting = nil }
        if placement == .notch {
            let builtIn = NSScreen.screens.first { $0.auxiliaryTopRightArea != nil } ?? screen
            let notch = PanelLayout.Notch(screen: builtIn.frame, visible: builtIn.visibleFrame,
                                          rightArea: builtIn.auxiliaryTopRightArea, menuHeight: NSStatusBar.system.thickness)
            size = notch.size
            baseline = notch.baseline
            current = DesktopMotion(position: notch.foot)
            pet.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        } else {
            size = settings.size
            baseline = ceil(size * 0.08)
            updateBounds(screen)
            if restore {
                let fallback = neighbours.isEmpty
                    ? CGPoint(x: screen.visibleFrame.maxX - max(size, 102), y: footBounds.minY + 5)
                    : Spacing.spawn(in: footBounds, size: size, avoiding: neighbours)
                let valid = point.flatMap { screen.frame.contains($0) ? $0 : nil }
                current = DesktopMotion(position: valid ?? fallback)
            }
            pet.level = .floating
        }
        let height = placement == .notch ? size + 2 * baseline : ceil(size * 1.54) + baseline
        let box = CGSize(width: ceil(size * 1.10), height: height)
        if pet.frame.size != box { pet.setContentSize(box) }
        if settings.shown && !pet.isVisible { pet.orderFrontRegardless() }
        if !settings.shown && pet.isVisible { pet.orderOut(nil) }
        sprite.invalidateFrame()
    }

    func reset() {
        state.setPosition(nil, for: species)
        state.update(species) { $0.place(.stay) }
        guard let value = state.members.first(where: { $0.species == species }) else { return }
        let others = desktop.pets.compactMap { $0 === self ? nil : $0.neighbour }
        configure(value, neighbours: others, reset: true)
        desktop.tick()
    }

    func savePosition() {
        if placement != .notch && placement != .follow && config != nil {
            state.setPosition(current.position, for: species)
        }
    }

    private func drag(to pointer: CGPoint) {
        guard let mouseDown, placement != .notch else { return }
        let delta = CGPoint(x: pointer.x - mouseDown.pointer.x, y: pointer.y - mouseDown.pointer.y)
        guard dragging || hypot(delta.x, delta.y) > 3 else { return }
        if !dragging && placement != .stay { state.update(species) { $0.place(.stay) } }
        dragging = true
        if let screen = screen(for: pointer), screen != homeScreen { updateBounds(screen) }
        current = DesktopMotion(position: CGPoint(x: mouseDown.origin.x + delta.x, y: mouseDown.origin.y + delta.y))
        desktop.tick()
    }

    private func drop() {
        guard mouseDown != nil else { return }
        mouseDown = nil
        if dragging {
            dragging = false
            savePosition()
        } else {
            react()
        }
    }

    func react() {
        tap = CACurrentMediaTime()
        desktop.refreshTimer()
    }

    private func contextMenu(_ event: NSEvent) {
        let menu = NSMenu()
        var options: [(String, Selector)] = [
            ("Edit \(species.name)…", #selector(openControls)),
            ("Surprise Me", #selector(shuffle)),
            ("Roam", #selector(roam))
        ]
        if state.members.count > 1 { options.append(("Remove \(species.name)", #selector(remove))) }
        options.append((state.members.count > 1 ? "Hide Party" : "Hide Companion", #selector(hide)))
        for (title, action) in options { menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Pocket", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menuTracking = true
        NSMenu.popUpContextMenu(menu, with: event, for: sprite)
        menuTracking = false
    }

    @objc private func openControls() { state.select(species); desktop.showControls() }
    @objc private func shuffle() { state.select(species); state.shuffle() }
    @objc private func remove() { state.remove(species) }
    @objc private func roam() { state.update(species) { $0.act(.walk); $0.place(.roam) } }
    @objc private func hide() { state.settings.shown = false }

    func previewPose(at now: Double, facing: Int?) -> PartyPose {
        let heading = facing ?? (placement == .roam ? current.direction : 1)
        return PartyPose(sheet: sheet, behavior: isGreeting ? .walk : mood, direction: heading,
                         elapsed: now - start, motion: config?.motion ?? .pixel, tapAge: now - tap,
                         reaction: greeting?.reaction)
    }

    func refreshBehavior(at now: Double) {
        guard let settings = config else { return }
        if now - lastMoodCheck > 1 || lastMoodCheck == 0 {
            resting = settings.behavior(at: Date())
            lastMoodCheck = now
        }
    }

    func greetingMember(at now: Double) -> Greetings.Member? {
        guard let neighbour, let homeScreen, pet.isVisible else { return nil }
        let ready = resting != .sleep && mouseDown == nil && !menuTracking && now - tap > 1.05
        return .init(species: species, body: neighbour, screen: homeScreen.frame, available: ready)
    }

    func tick(now: Double, dt: Double, reduced: Bool, pointer: CGPoint,
              neighbours: [Spacing.Neighbour], greeting: GreetingPose?) {
        guard let settings = config else { return }
        self.greeting = greeting
        let canMove = !isGreeting && !reduced && !menuTracking && mouseDown == nil && settings.shown && now - tap > 0.65
        if canMove && placement == .follow && resting != .sleep,
           homeScreen?.frame.contains(pointer) != true, let target = screen(for: pointer), target != homeScreen {
            updateBounds(target)
        }
        let awake = placement == .follow ? resting != .sleep : resting == .walk
        let previous = current.position
        moving = placement != .notch && current.step(dt: dt, placement: placement, bounds: footBounds,
                                                       target: pointer, canWalk: canMove && awake, size: size)
        if moving && !neighbours.isEmpty && footBounds.contains(previous) {
            current.position = Spacing.steer(from: previous, to: current.position, size: size,
                                             in: footBounds, avoiding: neighbours)
        }
        if moving {
            mood = .walk
        } else if (placement == .roam || placement == .follow) && resting == .walk && settings.shown {
            mood = .chill
        } else {
            mood = resting
        }
        guard settings.shown && pet.isVisible else { return }
        let elapsed = now - start
        let origin = CGPoint(x: (current.position.x - pet.frame.width / 2).rounded(), y: (current.position.y - baseline).rounded())
        if pet.frame.origin != origin { pet.setFrameOrigin(origin) }
        let pixels = sprite.drawableSize
        let scale = pet.backingScaleFactor
        // Only the walk strips have eight headings. Hold the first pose while
        // greeting, with the hop driven by the shared encounter clock.
        let data = Uniforms(drawable: pixels, sheet: sheet, behavior: isGreeting ? .walk : mood,
                            direction: greeting?.direction ?? current.direction, elapsed: isGreeting ? 0 : elapsed,
                            motion: settings.motion, size: size * scale, baseline: pixels.height - baseline * scale,
                            scene: nil, tapAge: now - tap, reduced: reduced, notch: placement == .notch,
                            reaction: greeting?.reaction)
        if pixels.width > 0 && pixels.height > 0 { sprite.render(sheet: sheet, frame: data) }
        if settings.motion == .smooth && !moving && !isGreeting && !reduced {
            let next = sheet.atlas.sample(mood, direction: current.direction, elapsed: elapsed + 0.05, motion: .smooth)
            transitionNear = data.pose.z > 0 || next.blend > 0 || Float(next.current.minX) != data.frames.x
        } else {
            transitionNear = false
        }
        if mouseDown == nil && !menuTracking {
            let local = CGPoint(x: (pointer.x - origin.x) * scale, y: (pet.frame.maxY - pointer.y) * scale)
            let ignore = settings.clickThrough || !sheet.contains(local, uniforms: data)
            if pet.ignoresMouseEvents != ignore { pet.ignoresMouseEvents = ignore }
        }
    }
}
