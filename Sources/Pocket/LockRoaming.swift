import CoreGraphics

/// A temporary set of routes. Desktop coordinates seed each member once,
/// and none of the resulting positions are written back to the desktop.
struct LockRoaming {
    struct Member {
        let species: PokemonCompanion
        let screen: CGRect
        let position: CGPoint
        let size: CGFloat
    }

    struct Frame {
        let position: CGPoint
        let size: CGFloat
        let direction: Int
        let moving: Bool
        let reaction: GreetingReaction?
        let isGreeting: Bool
    }

    private struct Layout: Equatable {
        let screen: CGRect
        let bounds: CGRect
        let size: CGFloat

        init?(_ member: Member) {
            let display = member.screen
            guard !display.isEmpty, display.minX.isFinite, display.minY.isFinite,
                  display.maxX.isFinite, display.maxY.isFinite, member.size.isFinite else { return nil }
            let margin = min(16, max(6, display.height * 0.015))
            let strip = CGRect(x: display.minX, y: display.minY + display.height * 0.30,
                               width: display.width, height: display.height * 0.38)
                .insetBy(dx: margin, dy: margin)
            // Leave some vertical travel even when a large pet moves to a small display.
            let side = min(member.size, floor(min(strip.width / 1.25, strip.height / 2)))
            guard !strip.isEmpty, side >= 16 else { return nil }
            // These are foot-centre limits. Reserve the complete Metal surface
            // above the feet for the hop and mark, and below them for the shadow.
            let halfWidth = ceil(side * 0.55)
            let below = ceil(side * 0.08)
            screen = display
            size = side
            bounds = CGRect(x: strip.minX + halfWidth, y: strip.minY + below,
                            width: strip.width - 2 * halfWidth, height: strip.height - below - ceil(side * 1.54))
        }

        func spawn(from point: CGPoint, avoiding neighbours: [Spacing.Neighbour]) -> CGPoint {
            let projected = CGPoint(x: min(bounds.maxX, max(bounds.minX, point.x)),
                                    y: min(bounds.maxY, max(bounds.minY, point.y)))
            let crowded = neighbours.contains { other in
                let offset = other.offset(from: projected, size: size)
                return hypot(offset.dx, offset.dy) < (other.size + size) / 2 + 8
            }
            return crowded ? Spacing.spawn(in: bounds, size: size, avoiding: neighbours) : projected
        }
    }

    private struct Route {
        let layout: Layout
        var motion: DesktopMotion
        var body: Spacing.Neighbour { .init(foot: motion.position, size: layout.size) }
    }

    private var routes: [PokemonCompanion: Route] = [:]
    private var greetings = Greetings()
    private var lastStep: Double?

    mutating func step(at now: Double, members: [Member], greetingsEnabled: Bool) -> [PokemonCompanion: Frame] {
        guard now.isFinite, !members.isEmpty else {
            self = LockRoaming()
            return [:]
        }
        if let lastStep, now < lastStep { self = LockRoaming() }
        let dt = now - (lastStep ?? now)
        lastStep = now

        // Keep existing routes first so adding or reordering pets cannot move them.
        var active: [PokemonCompanion: Route] = [:]
        var layout: [PokemonCompanion: Layout] = [:]
        for member in members {
            guard let area = Layout(member) else { continue }
            layout[member.species] = area
            if let route = routes[member.species], route.layout == area { active[member.species] = route }
        }
        var snapshot: [Greetings.Member] = []
        for member in members {
            guard let area = layout.removeValue(forKey: member.species) else { continue }
            if active[member.species] == nil {
                let others = active.values.compactMap { $0.layout.screen == area.screen ? $0.body : nil }
                let foot = area.spawn(from: member.position, avoiding: others)
                active[member.species] = Route(layout: area, motion: DesktopMotion(position: foot))
            }
            guard let route = active[member.species] else { continue }
            snapshot.append(.init(species: member.species, body: route.body, screen: area.screen, available: true))
        }

        let poses = greetings.update(at: now, members: greetingsEnabled ? snapshot : [])
        var frames: [PokemonCompanion: Frame] = [:]
        for member in snapshot {
            guard var route = active[member.species] else { continue }
            let pose = poses[member.species]
            let area = route.layout
            let moved = route.motion.step(dt: dt, placement: .roam, bounds: area.bounds,
                                          target: .zero, canWalk: pose == nil, size: area.size)
            if moved {
                let others = snapshot.compactMap { other in
                    other.screen == member.screen && other.species != member.species ? other.body : nil
                }
                route.motion.position = Spacing.steer(from: member.body.foot, to: route.motion.position,
                                                      size: area.size, in: area.bounds, avoiding: others)
            }
            active[member.species] = route
            frames[member.species] = Frame(position: route.motion.position, size: area.size,
                                            direction: pose?.direction ?? route.motion.direction, moving: moved,
                                            reaction: pose?.reaction, isGreeting: pose != nil)
        }
        routes = active
        return frames
    }
}
