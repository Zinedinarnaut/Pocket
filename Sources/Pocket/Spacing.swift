import CoreGraphics

enum Spacing {
    struct Neighbour {
        let foot: CGPoint
        let size: CGFloat

        // Compare body centres, since the feet of a small and a large pet
        // can be far apart while the two sprites appear to overlap.
        func offset(from point: CGPoint, size otherSize: CGFloat) -> CGVector {
            CGVector(dx: foot.x - point.x, dy: foot.y - point.y + (size - otherSize) / 2)
        }
    }

    static func spawn(in bounds: CGRect, size: CGFloat, avoiding neighbours: [Neighbour]) -> CGPoint {
        // Start near the Dock on the right. Pick the grid cell with the most
        // clearance even on a display too small for the whole group to fit.
        var best = CGPoint.zero
        var clearance = -CGFloat.infinity
        for row in 0..<7 {
            for column in 0..<9 {
                let point = CGPoint(x: bounds.maxX - (CGFloat(column) + 0.5) * bounds.width / 9,
                                    y: bounds.minY + (CGFloat(row) + 0.5) * bounds.height / 7)
                var nearest = CGFloat.infinity
                for neighbour in neighbours {
                    let delta = neighbour.offset(from: point, size: size)
                    nearest = min(nearest, hypot(delta.dx, delta.dy) - (size + neighbour.size) / 2)
                }
                if nearest > clearance {
                    best = point
                    clearance = nearest
                }
            }
        }
        return best
    }

    static func steer(from previous: CGPoint, to proposed: CGPoint, size: CGFloat,
                      in bounds: CGRect, avoiding neighbours: [Neighbour]) -> CGPoint {
        let dx = proposed.x - previous.x, dy = proposed.y - previous.y
        let stride = hypot(dx, dy)
        guard stride > 0, !neighbours.isEmpty else { return proposed }
        var turn: CGFloat = 0
        for neighbour in neighbours {
            let delta = neighbour.offset(from: previous, size: size)
            // Express the neighbour's position in body widths along and
            // across our path. Fade the sidestep out as we pass.
            let unit = stride * (size + neighbour.size) / 2
            let ahead = (dx * delta.dx + dy * delta.dy) / unit
            let side = (dx * delta.dy - dy * delta.dx) / unit
            guard ahead > 0, ahead < 2.5, abs(side) < 1.3 else { continue }
            let weight = min(1, 2.5 - ahead, 3 * ahead) * min(1, 1.3 - abs(side))
            // Bias head-on passes to each pet's left. A continuous response
            // avoids alternating sides when the target is near another pet.
            turn += weight * min(1, max(-1, 0.5 - 5 * side))
        }
        guard turn != 0 else { return proposed }
        // Limit the turn to 45° and keep the original stride. At a screen
        // edge, take the original step rather than blocking the route.
        turn = min(1, max(-1, turn))
        let scale = 1 / hypot(1, turn)
        let point = CGPoint(x: previous.x + (dx - dy * turn) * scale,
                            y: previous.y + (dy + dx * turn) * scale)
        return bounds.contains(point) ? point : proposed
    }
}
