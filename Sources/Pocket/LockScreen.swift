import AppKit
import QuartzCore
import OSLog

/// An independent, display-only sprite. The desktop panel, menu, event handlers
/// and user interaction state never move into the locked session.
@MainActor
private final class LockPet: NSPanel {
    let sprite: SpriteView
    private let artwork: SpriteSheet
    private let start = CACurrentMediaTime() - Double.random(in: 0...0.8)
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override var acceptsFirstResponder: Bool { false }

    init(sheet: SpriteSheet, renderer: MetalRenderer, testing: Bool) {
        artwork = sheet
        sprite = SpriteView(renderer: renderer)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        ignoresMouseEvents = true
        isMovable = false
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isRestorable = false
        isExcludedFromWindowsMenu = true
        isReleasedWhenClosed = false
        backgroundColor = .clear
        collectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
        canBecomeVisibleWithoutLogin = true
        level = .screenSaver
        if testing { alphaValue = 0 }
        contentView = sprite
    }

    func draw(_ pose: LockRoaming.Frame, now: Double, motion: CompanionMotion) {
        let size = pose.size
        let width = ceil(size * 1.10)
        let baseline = ceil(size * 0.08)
        let origin = CGPoint(x: (pose.position.x - width / 2).rounded(), y: (pose.position.y - baseline).rounded())
        let box = CGSize(width: width, height: ceil(size * 1.54) + baseline)
        if frame.size != box { setContentSize(box) }
        if frame.origin != origin { setFrameOrigin(origin) }
        let pixels = sprite.drawableSize
        guard pixels.width > 0, pixels.height > 0 else { return }
        let data = Uniforms(drawable: pixels, sheet: artwork, behavior: pose.moving || pose.isGreeting ? .walk : .chill,
                            direction: pose.direction, elapsed: pose.isGreeting ? 0 : now - start,
                            motion: motion, size: size * backingScaleFactor,
                            baseline: pixels.height - baseline * backingScaleFactor,
                            scene: nil, tapAge: -1, reduced: false, reaction: pose.reaction)
        sprite.render(sheet: artwork, frame: data)
    }
}

/// Optional macOS 27 window integration adapted from Lakr Aream's SkyLightWindow
/// (MIT, a28588bc5222b8daf6c4b46afb462a5d31495685). Only the dedicated,
/// non-interactive LockPet panels are eligible. Require every operation to work.
@MainActor
private final class LockLayer {
    private static let log = Logger(subsystem: "com.zinedinarnaut.Pocket", category: "LockScreen")
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias Visibility = @convention(c) (Int32, CFArray) -> Void
    private typealias Assign = @convention(c) (Int32, UInt64, CFArray, Int32) -> Void
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias Destroy = @convention(c) (Int32, UInt64) -> Void

    private let connection: Int32
    private let space: UInt64
    private let assign: Assign
    private let copySpaces: CopySpaces
    private let hide: Visibility
    private let destroy: Destroy
    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
                                        RTLD_LAZY | RTLD_LOCAL)

    init?() {
        guard LockScreen.supportedOS,
              let handle = Self.library,
              let main = dlsym(handle, "SLSMainConnectionID"),
              let create = dlsym(handle, "SLSSpaceCreate"),
              let level = dlsym(handle, "SLSSpaceSetAbsoluteLevel"),
              let show = dlsym(handle, "SLSShowSpaces"),
              let hide = dlsym(handle, "SLSHideSpaces"),
              let assign = dlsym(handle, "SLSSpaceAddWindowsAndRemoveFromSpaces"),
              let copySpaces = dlsym(handle, "SLSCopySpacesForWindows"),
              let destroy = dlsym(handle, "SLSSpaceDestroy") else {
            Self.log.error("Unsupported system version or missing window functions.")
            return nil
        }
        self.assign = unsafeBitCast(assign, to: Assign.self)
        self.copySpaces = unsafeBitCast(copySpaces, to: CopySpaces.self)
        self.hide = unsafeBitCast(hide, to: Visibility.self)
        self.destroy = unsafeBitCast(destroy, to: Destroy.self)
        connection = unsafeBitCast(main, to: Connection.self)()
        guard connection != 0 else { Self.log.error("No window connection."); return nil }
        space = unsafeBitCast(create, to: Create.self)(connection, 1, 0)
        guard space > 0 else { Self.log.error("No decoration space."); return nil }
        // Same presentation plane as lock-screen notifications.
        let result = unsafeBitCast(level, to: SetLevel.self)(connection, space, 400)
        guard result == 0 else {
            Self.log.error("Decoration level failed (\(result)).")
            self.destroy(connection, space)
            return nil
        }
        unsafeBitCast(show, to: Visibility.self)(connection, [space] as CFArray)
    }

    func present(_ pet: LockPet) -> Bool {
        guard pet.ignoresMouseEvents, !pet.canBecomeKey, !pet.canBecomeMain,
              pet.contentView === pet.sprite, pet.windowNumber > 0 else {
            Self.log.error("Invalid decoration panel.")
            return false
        }
        // Check the actual membership of this one Pocket window. The space
        // mutation functions don't reliably return a status on macOS 27.
        let window = [pet.windowNumber] as CFArray
        assign(connection, space, window, 7)
        // The desktop-only search mask (0x07) omits the extra overlay space.
        guard let spaces = copySpaces(connection, 0x0f, window)?.takeRetainedValue() as? [NSNumber],
              spaces == [NSNumber(value: space)] else {
            Self.log.error("Decoration panel did not join its space.")
            return false
        }
        pet.orderFrontRegardless()
        return pet.isVisible
    }

    func close() {
        hide(connection, [space] as CFArray)
        destroy(connection, space)
    }
}

@MainActor
final class LockScreen {
    // This integration is version-specific. Keep desktop roaming available
    // if a later macOS changes its Lock Screen.
    static let supportedOS = ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27

    private let log = Logger(subsystem: "com.zinedinarnaut.Pocket", category: "LockScreen")
    private var layer: LockLayer?
    private var windows: [PokemonCompanion: LockPet] = [:]
    private var routes = LockRoaming()
    private var failed = false
    var count: Int { windows.count }

    func stop() {
        for window in windows.values { window.close() }
        windows.removeAll()
        layer?.close()
        layer = nil
        routes = LockRoaming()
        failed = false
    }

    func update(now: Double, pets: [DesktopPet], renderer: MetalRenderer,
                motion: CompanionMotion, greetings: Bool, testing: Bool) {
        guard !failed else { return }
        let members = pets.compactMap(\.lockMember)
        guard !members.isEmpty else { stop(); return }
        let previousCount = windows.count
        if layer == nil { layer = LockLayer() }
        guard let layer else { unavailable(); return }
        let frames = routes.step(at: now, members: members, greetingsEnabled: greetings)
        for name in Array(windows.keys) where frames[name] == nil {
            windows.removeValue(forKey: name)?.close()
        }
        for pet in pets {
            guard let frame = frames[pet.species] else { continue }
            if let window = windows[pet.species] {
                window.draw(frame, now: now, motion: motion)
            } else {
                let window = LockPet(sheet: pet.sheet, renderer: renderer, testing: testing)
                window.draw(frame, now: now, motion: motion)
                guard layer.present(window) else {
                    window.close()
                    unavailable()
                    return
                }
                windows[pet.species] = window
            }
        }
        if !testing && previousCount != windows.count {
            log.info("Placed \(self.windows.count, privacy: .public) passive companion panels.")
        }
    }

    private func unavailable() {
        stop()
        failed = true
        log.error("Lock Screen decorations unavailable. Continuing with desktop roaming.")
    }

    // Only the isolated self-check has zero-alpha panels.
    var testFrames: [PokemonCompanion: CGPoint] {
        windows.compactMapValues {
            guard $0.alphaValue == 0, $0.isVisible, $0.ignoresMouseEvents, !$0.canBecomeKey,
                  !$0.canBecomeMain, $0.sprite.frameData?.viewport.w == -1 else { return nil }
            return $0.frame.origin
        }
    }
}
