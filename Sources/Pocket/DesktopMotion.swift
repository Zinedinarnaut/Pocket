import Foundation
import CoreGraphics

enum Placement: String, CaseIterable, Identifiable {
    case stay, roam, follow, notch

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .stay: "pin"
        case .roam: "arrow.up.and.down.and.arrow.left.and.right"
        case .follow: "cursorarrow"
        case .notch: "macbook"
        }
    }
}

/// Positions are foot centres in AppKit screen coordinates. The caller insets
/// the screen bounds to account for the sprite and its surrounding effects.
struct DesktopMotion {
    var position: CGPoint
    var direction = 6
    private var placement: Placement?
    private var route: [CGPoint] = []
    private var routeBounds: CGRect = .zero
    private var random: RouteRandom
    private var speed: CGFloat = 0
    private var pause = 0.0
    private var following = false

    init(position: CGPoint, seed: UInt64 = .random(in: .min ... .max)) {
        self.position = position
        random = RouteRandom(state: seed)
    }

    /// Returns true only for walking steps. A screen resize can move even a
    /// sleeping companion back into view without changing its pose.
    mutating func step(dt: Double, placement: Placement, bounds: CGRect,
                       target: CGPoint, canWalk: Bool, size: CGFloat) -> Bool {
        position = clamped(position, to: bounds)
        if self.placement != placement {
            self.placement = placement
            route.removeAll()
            speed = 0
            direction = 6
            pause = 0
            following = false
        }
        guard canWalk else {
            following = false
            return false
        }
        guard dt.isFinite, dt > 0 else { return false }
        // Avoid a leap when the display wakes or a tracking loop ends.
        let delta = min(dt, 0.1)
        switch placement {
        case .stay, .notch:
            return false
        case .roam:
            return roam(delta, bounds: bounds, size: size)
        case .follow:
            return follow(delta, bounds: bounds, target: target, size: size)
        }
    }

    private mutating func roam(_ dt: Double, bounds: CGRect, size: CGFloat) -> Bool {
        if routeBounds != bounds {
            routeBounds = bounds
            route.removeAll()
            pause = 0
            speed = 0
        }
        if pause > 0 {
            pause -= dt
            return false
        }
        if route.isEmpty {
            // Visit one random spot per quadrant before starting another tour.
            // Shuffle the order so the companion doesn't trace a fixed circuit.
            for column in 0...1 {
                for row in 0...1 {
                    let x = (CGFloat(column) + CGFloat.random(in: 0..<1, using: &random)) / 2
                    let y = (CGFloat(row) + CGFloat.random(in: 0..<1, using: &random)) / 2
                    route.append(CGPoint(x: bounds.minX + x * bounds.width, y: bounds.minY + y * bounds.height))
                }
            }
            route.shuffle(using: &random)
            // Prefer a first leg with noticeable movement in both axes.
            if let index = route.lastIndex(where: {
                abs($0.x - position.x) >= bounds.width * 0.15 && abs($0.y - position.y) >= bounds.height * 0.2
            }) {
                route.swapAt(index, route.count - 1)
            }
        }

        guard let goal = route.last else { return false }
        let dx = goal.x - position.x
        let dy = goal.y - position.y
        let distance = hypot(dx, dy)
        // Normalise the stride so travelling diagonally is no faster. Ease in
        // and out of a walk while keeping very large displays traversable.
        let cruise = min(145, max(85, size * 0.9, hypot(bounds.width, bounds.height) / 17))
        speed = min(cruise, speed + dt * 520, max(18, distance * 5))
        let step = speed * dt
        if distance > 0 { face(dx: dx, dy: dy, keepHeading: false) }
        if distance <= step {
            position = route.removeLast()
            pause = Double.random(in: 1...3, using: &random)
            speed = 0
        } else {
            position.x += dx / distance * step
            position.y += dy / distance * step
        }
        return distance > 0
    }

    private mutating func follow(_ dt: Double, bounds: CGRect, target: CGPoint, size: CGFloat) -> Bool {
        guard target.x.isFinite, target.y.isFinite else { return false }
        let goal = clamped(CGPoint(x: target.x, y: target.y - size / 2), to: bounds)
        let dx = goal.x - position.x
        let dy = goal.y - position.y
        let distance = hypot(dx, dy)
        // Give the pointer a clear margin around the sprite. Once settled,
        // ignore small cursor movements, including attempts to pet it.
        let remaining = distance - (size * 0.75 + 16)
        guard remaining > (following ? 0.25 : 22) else {
            following = false
            return false
        }
        let speed = min(480, max(20, remaining * 4.5))
        let fraction = min(remaining, speed * dt) / distance
        position.x += dx * fraction
        position.y += dy * fraction
        face(dx: dx, dy: dy, keepHeading: following)
        following = true
        return true
    }

    private mutating func face(dx: CGFloat, dy: CGFloat, keepHeading: Bool) {
        // Sprite rows start facing down and turn towards screen right.
        // A 0.1-sector margin stops flicker at the seam between poses.
        let heading = atan2(dx, -dy) * 4 / .pi
        if !keepHeading || abs((heading - CGFloat(direction)).remainder(dividingBy: 8)) > 0.6 {
            direction = (Int(heading.rounded()) + 8) % 8
        }
    }

    private func clamped(_ point: CGPoint, to rect: CGRect) -> CGPoint {
        CGPoint(x: min(rect.maxX, max(rect.minX, point.x)),
                y: min(rect.maxY, max(rect.minY, point.y)))
    }
}

/// Each companion has its own random sequence. Tests can replay a specific walk.
private struct RouteRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
