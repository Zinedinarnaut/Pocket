import AppKit
import Metal

/// Exercised by script/build_and_run.sh --self-test in a separate, invisible
/// app instance. Read back real GPU results, including fully transparent texels.
@MainActor
enum SelfCheck {
    /// Desktop coalesces changes on the next main loop turn. Wait for the
    /// resulting window or frame instead of assuming a specific frame rate.
    private static func waitFor(_ description: String, _ ready: () -> Bool) async throws {
        for _ in 0..<80 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw PocketError.missing(description)
    }

    private static func checkGreeting(desktop: Desktop, state: PocketState) async throws {
        // Retire both former windows and any encounters from the roaming test.
        for member in state.members where member.species != .pikachu { state.remove(member.species) }
        try await waitFor("cleared party") { desktop.pets.map(\.species) == [.pikachu] }
        state.choose(.zekrom)
        state.add(.reshiram)
        for species in [PokemonCompanion.zekrom, .reshiram] {
            state.update(species) {
                $0.size = 54
                $0.place(.stay)
                $0.act(species == .reshiram ? .sleep : .chill)
            }
        }
        try await waitFor("stationary pair") {
            desktop.pets.map(\.species) == [.zekrom, .reshiram] &&
                desktop.pets.allSatisfy { $0.placement == .stay && $0.sprite.frameData != nil } &&
                desktop.pets.last?.mood == .sleep
        }
        let left = desktop.pets[0], right = desktop.pets[1]
        guard let screen = left.sprite.window?.screen?.visibleFrame else { throw PocketError.missing("pair display") }
        // Drive the window callbacks without changing the actual mouse position.
        for (pet, offset) in [(left, CGFloat(-40)), (right, 40)] {
            let goal = CGPoint(x: screen.midX + offset, y: screen.midY)
            pet.sprite.down?(pet.position)
            pet.sprite.drag?(CGPoint(x: goal.x, y: goal.y + 12))
            pet.sprite.drag?(goal)
            pet.sprite.up?()
            guard hypot(pet.position.x - goal.x, pet.position.y - goal.y) < 0.01 else {
                throw PocketError.missing("positioned greeting partner")
            }
        }
        desktop.tick()
        guard !left.isGreeting && !right.isGreeting else { throw PocketError.missing("sleep prevented greeting") }
        state.update(.reshiram) { $0.act(.chill) }
        let settings = state.members
        let selected = state.selected
        let saved = settings.map { state.position(for: $0.species) }

        @MainActor func hasBubble(_ pet: DesktopPet) -> Bool {
            guard let greeting = pet.sprite.frameData?.greeting else { return false }
            return greeting.x > 0 && (0...1).contains(greeting.y)
        }
        // The opening bubble and the reply may never share a frame.
        try await waitFor("nearby companions greeting") { left.isGreeting && right.isGreeting }
        try await waitFor("first greeting bubble") { hasBubble(left) || hasBubble(right) }
        let responder = hasBubble(left) ? right : left
        try await waitFor("other companion replying") {
            left.isGreeting && right.isGreeting && hasBubble(responder)
        }
        guard state.members == settings, state.selected == selected,
              settings.map({ state.position(for: $0.species) }) == saved else {
            throw PocketError.missing("unchanged party preferences during greeting")
        }
        state.update(.reshiram) { $0.act(.sleep) }
        try await waitFor("sleep interrupted both greetings") {
            right.mood == .sleep && [left, right].allSatisfy {
                !$0.isGreeting && ($0.sprite.frameData?.greeting.x ?? 1) <= 0
            }
        }
        state.greetingsEnabled = false
        state.update(.reshiram) { $0.act(.chill) }
        try await waitFor("no greeting when disabled") {
            right.mood == .chill && !left.isGreeting && !right.isGreeting
        }
        state.greetingsEnabled = true
        state.roamAll()
        try await waitFor("roaming pair stopped to greet") {
            left.placement == .roam && right.placement == .roam && left.isGreeting && right.isGreeting
        }
        let held = desktop.pets.map(\.position)
        try await waitFor("shared final reaction") {
            guard let first = left.sprite.frameData?.greeting, let second = right.sprite.frameData?.greeting else {
                return false
            }
            return first.x > 0 && first == second && first.y > 0.1 &&
                desktop.pets.map(\.position) == held && state.greetingPartner == .zekrom
        }
        try await waitFor("both resumed their routes") {
            !left.isGreeting && !right.isGreeting && state.greetingPartner == nil &&
                zip(desktop.pets, held).allSatisfy { $0.position != $1 && $0.placement == .roam }
        }
        state.remove(.reshiram)
        try await waitFor("no greeting after removal") {
            desktop.pets.count == 1 && desktop.selected === left && !left.isGreeting &&
                (left.sprite.frameData?.greeting.x ?? 1) <= 0
        }
    }

    static func run(renderer: MetalRenderer, directory: URL, panel: NSPanel, desktop: Desktop, state: PocketState) async throws {
        func require(_ predicate: Bool, _ description: String) throws {
            if !predicate { throw PocketError.missing(description) }
        }
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard let first = desktop.selected, desktop.pets.count == 1 else { throw PocketError.missing("solo companion") }
        try await waitFor("first live Metal frames") { desktop.preview.frameData != nil && first.sprite.frameData != nil }
        try require(panel.isVisible && first.sprite.window?.isVisible == true, "initial windows")
        let initial = first.position
        state.settings.place(.notch)
        try await waitFor("notch placement") {
            first.placement == .notch && first.position != initial && first.sprite.bounds.width <= 36
        }
        state.settings.place(.stay)
        try await waitFor("return from notch") { first.position == initial && first.sprite.bounds.width > 36 }
        state.settings.shown = false
        try await waitFor("hide") { first.sprite.window?.isVisible == false }
        state.browsing = true
        try await waitFor("preview suspended in picker") { desktop.preview.frameData == nil }
        let lastPreview = desktop.preview.lastDraw
        state.choose(.gengar)
        state.settings.place(.roam)
        try await waitFor("show and picker return") {
            desktop.preview.lastDraw > lastPreview && desktop.selected?.sprite.window?.isVisible == true
        }
        guard let solo = desktop.selected, solo.species == .gengar else { throw PocketError.missing("picker selection") }
        if !reduced {
            try await waitFor("roaming across both desktop axes") {
                solo.position.x != initial.x && solo.position.y != initial.y
            }
        }
        state.didPet()
        try await waitFor("pet reaction") { (solo.sprite.frameData?.pose.w ?? -1) >= 0 }

        let lineup: [PokemonCompanion] = [.pikachu, .eevee, .squirtle, .bulbasaur, .reshiram, .zekrom]
        state.choose(.pikachu)
        state.settings.place(.stay)
        for pokemon in lineup.dropFirst() { state.add(pokemon) }
        try await waitFor("six Metal windows") {
            desktop.pets.map(\.species) == lineup && desktop.pets.allSatisfy {
                $0.sprite.window?.isVisible == true && $0.sprite.frameData != nil
            }
        }
        let party = desktop.pets
        try require(Set(party.compactMap { $0.sprite.window?.windowNumber }).count == lineup.count, "distinct windows")
        state.roamAll()
        try await waitFor("Roam All") { party.allSatisfy { $0.placement == .roam } }
        let origins = party.map(\.position)
        if reduced {
            try await Task.sleep(for: .milliseconds(125))
            try require(party.map(\.position) == origins, "Reduce Motion kept the party still")
        } else {
            try await waitFor("movement of all six companions") {
                zip(party, origins).allSatisfy { pet, start in
                    hypot(pet.position.x - start.x, pet.position.y - start.y) > 1
                }
            }
        }

        let chosen = party[1]
        let widths = party.map { $0.sprite.bounds.width }
        state.select(.eevee)
        state.settings.size = 128
        try await waitFor("individual size change and preview selection") {
            guard let focus = desktop.preview.frameData else { return false }
            let center = focus.destination.x + focus.destination.z / 2
            let expected = Float(SpriteView.partyCenters(count: party.count)[1]) * focus.viewport.x
            return desktop.selected === chosen && chosen.sprite.bounds.width > widths[1] &&
                chosen.sprite.frameData != nil && abs(center - expected) <= 1
        }
        try require(zip(party, widths).allSatisfy { pet, width in
            pet === chosen || pet.sprite.bounds.width == width
        }, "other companions kept their sizes")
        state.didPet()
        try await waitFor("selected companion reaction") {
            (chosen.sprite.frameData?.pose.w ?? -1) >= 0 && (desktop.preview.frameData?.pose.w ?? -1) >= 0
        }
        try require(party.allSatisfy { $0 === chosen || $0.sprite.frameData?.pose.w == -1 }, "independent reactions")
        let dragged = party[2]
        let beforeDrag = dragged.position
        let middle = dragged.sprite.window?.screen?.visibleFrame.midX ?? 0
        let dragTarget = CGPoint(x: beforeDrag.x + (beforeDrag.x > middle ? -24 : 24), y: beforeDrag.y)
        dragged.sprite.down?(beforeDrag)
        dragged.sprite.drag?(dragTarget)
        dragged.sprite.up?()
        try await waitFor("only the dragged companion stays") {
            dragged.placement == .stay && dragged.position != beforeDrag && desktop.selected === chosen &&
                state.position(for: dragged.species) == dragged.position &&
                party.allSatisfy { $0 === dragged || $0.placement == .roam }
        }
        state.settings.shown = false
        try await waitFor("hide party") { party.allSatisfy { $0.sprite.window?.isVisible == false } }
        state.browsing = true
        try await waitFor("hidden party picker") { desktop.preview.window == nil || desktop.preview.isHiddenOrHasHiddenAncestor }
        let hiddenPreview = desktop.preview.lastDraw
        state.browsing = false
        try await waitFor("preview resumed while hidden") { desktop.preview.lastDraw > hiddenPreview }
        state.settings.shown = true
        try await waitFor("show party") {
            party.allSatisfy { $0.sprite.window?.isVisible == true && $0.sprite.frameData != nil }
        }
        state.remove(.eevee)
        try await waitFor("remove selected companion and retain remaining windows") {
            desktop.pets.count == 5 && desktop.selected != nil && chosen.sprite.window?.isVisible != true &&
                party.allSatisfy { $0 === chosen || $0.sprite.window?.isVisible == true }
        }
        try require(!state.lockScreenRoaming, "lock roaming initially off")
        desktop.simulateLock(true)
        try require(desktop.lockScreen.count == 0, "no decorations before opting in")
        let savedPositions = desktop.pets.map(\.position)
        let savedParty = state.members
        state.lockScreenRoaming = true
        let lock: String
        if reduced || !LockScreen.supportedOS {
            try await Task.sleep(for: .milliseconds(125))
            try require(desktop.lockScreen.count == 0, "no lock windows when roaming is unavailable")
            lock = reduced ? "Lock roaming suppressed by Reduce Motion." : "Lock roaming disabled outside macOS 27."
        } else {
            let expected = Set(desktop.pets.filter { $0.placement == .roam }.map(\.species))
            try require(expected.count == 4 && !expected.contains(dragged.species), "four active roamers")
            try await waitFor("passive Metal panels for the roamers") {
                Set(desktop.lockScreen.testFrames.keys) == expected
            }
            let starts = desktop.lockScreen.testFrames
            try await waitFor("motion in the independent lock windows") {
                let frames = desktop.lockScreen.testFrames
                return Set(frames.keys) == expected && frames != starts
            }
            state.lockScreenRoaming = false
            try await waitFor("remove lock windows on opt-out") { desktop.lockScreen.count == 0 }
            state.lockScreenRoaming = true
            try await waitFor("re-enter lock display") { desktop.lockScreen.testFrames.count == expected.count }
            desktop.simulateDisplaySleep(true)
            try require(desktop.lockScreen.count == 0, "no decorations while the display sleeps")
            desktop.simulateDisplaySleep(false)
            try await waitFor("restore after a locked wake") { desktop.lockScreen.testFrames.count == expected.count }
            state.settings.shown = false
            try await waitFor("hidden party removed from lock display") { desktop.lockScreen.count == 0 }
            state.settings.shown = true
            try await waitFor("restore visible party to lock display") { desktop.lockScreen.testFrames.count == expected.count }
            lock = "Simulated lock passed with four passive Metal windows, movement, opt-out, sleep, wake, hide and unlock."
        }
        try require(savedParty == state.members && savedPositions == desktop.pets.map(\.position),
                    "desktop party and positions unchanged during lock")
        desktop.simulateLock(false)
        try require(desktop.lockScreen.count == 0, "lock windows closed on unlock")
        state.lockScreenRoaming = false
        if !reduced { try await checkGreeting(desktop: desktop, state: state) }
        desktop.setPreview(active: false)
        state.settings.shown = false
        try await waitFor("hidden desktop") { desktop.pets.allSatisfy { $0.sprite.window?.isVisible == false } }
        let w = 96, h = 152
        let target = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        target.storageMode = .shared
        target.usage = .renderTarget
        guard let output = renderer.device.makeTexture(descriptor: target) else {
            throw PocketError.missing("self-test texture")
        }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        var frames = 0
        for pokemon in PokemonCompanion.allCases {
            try autoreleasepool {
                let sheet = try renderer.sheet(pokemon)
                try require(SpriteAtlas.thumbnail(pokemon) != nil, "\(pokemon.name) thumbnail")
                try require(Routines.shared.patterns[pokemon.id]?.count == 288, "\(pokemon.name) routine")
                for index in 0..<10 {
                    let behavior: CompanionBehavior = index == 9 ? .sleep : index == 8 ? .chill : .walk
                    let u = Uniforms(drawable: CGSize(width: w, height: h), sheet: sheet, behavior: behavior,
                                     direction: index, elapsed: 0.12, motion: .pixel, size: 88, baseline: 143,
                                     scene: nil, tapAge: -1, reduced: false)
                    guard let cmd = renderer.encode(to: output, sheet: sheet, uniforms: u) else {
                        throw PocketError.missing("command buffer")
                    }
                    cmd.commit()
                    cmd.waitUntilCompleted()
                    if let error = cmd.error { throw error }
                    output.getBytes(&pixels, bytesPerRow: 4 * w, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                    try require(pixels[3] == 0 && pixels.last == 0, "transparent margins")
                    var count = 0
                    for pixel in 0..<(w*h) where pixels[pixel * 4 + 3] == 255 {
                        let point = CGPoint(x: CGFloat(pixel % w) + 0.5, y: CGFloat(pixel / w) + 0.5)
                        if sheet.contains(point, uniforms: u) { count += 1 }
                    }
                    try require(count > 30 && !sheet.contains(.zero, uniforms: u), "\(pokemon.name) GPU pose \(index)")
                    frames += 1
                }
            }
        }
        let motion = reduced ? "Reduce Motion" : "independent roaming"
        let greeting = reduced ? "Greeting checks skipped for Reduce Motion." : "Greeting, reply, interruption and resumed roaming passed."
        let summary = """
        \(renderer.device.name) rendered \(frames) poses across \(PokemonCompanion.allCases.count) Pokémon. Transparency and hit tests passed.
        Solo notch and picker passed. Six windows passed \(motion), selection, resizing, dragging, reactions, hide/show and removal checks.
        \(greeting)
        \(lock)

        """
        try summary.write(to: directory.appendingPathComponent("render.txt"), atomically: true, encoding: .utf8)
    }
}
