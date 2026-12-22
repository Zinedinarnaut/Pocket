import Foundation
import ImageIO
import os

/// Absolute texel rectangles measured from the top-left of the sheet.
struct AtlasSample: Equatable, Sendable {
    let current: CGRect
    let next: CGRect
    let blend: Double
}

struct SpriteAtlas: Decodable, Sendable {
    private let walk: [Strip]
    private let chill: Strip
    private let sleep: Strip

    /// Use one scale = targetSize / side across every action and direction.
    /// Anchor each rectangle by its bottom centre to keep the ground line stable.
    let side: CGFloat

    private static let catalog: [String: SpriteAtlas] = {
        guard let url = Bundle.main.url(forResource: "atlas", withExtension: "json") else { return [:] }
        return (try? load(from: url)) ?? [:]
    }()

    static func load(from url: URL) throws -> [String: SpriteAtlas] {
        let result = try JSONDecoder().decode([String: SpriteAtlas].self, from: Data(contentsOf: url))
        for (name, atlas) in result {
            let strips = atlas.walk + [atlas.chill, atlas.sleep]
            guard atlas.walk.count == 8, atlas.side > 0, atlas.side <= 4096,
                  strips.allSatisfy({ $0.valid(for: atlas.side) }) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid sprite sheet for \(name)"))
            }
        }
        return result
    }

    static func forPokemon(_ pokemon: PokemonCompanion) -> SpriteAtlas? {
        catalog[pokemon.id]
    }

    static func url(for pokemon: PokemonCompanion) -> URL {
        (Bundle.main.resourceURL ?? Bundle.main.bundleURL)
            .appendingPathComponent("Sprites/\(pokemon.id).png")
    }

    private static let thumbnails = OSAllocatedUnfairLock(initialState: [String: CGImage]())

    static func thumbnail(_ pokemon: PokemonCompanion) -> CGImage? {
        if let cached = thumbnails.withLock({ $0[pokemon.id] }) { return cached }
        guard let atlas = forPokemon(pokemon),
              let source = CGImageSourceCreateWithURL(url(for: pokemon) as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let crop = sheet.cropping(to: atlas.chill.rect(0)),
              let context = CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Cropped images alone keep the full sheet alive. Cache only the small preview.
        context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        guard let image = context.makeImage() else { return nil }
        thumbnails.withLock { $0[pokemon.id] = image }
        return image
    }

    /// Walk rows in source order: S, SE, E, NE, N, NW, W, SW. Other actions face forward.
    func sample(_ behavior: CompanionBehavior, direction: Int = 0, elapsed: TimeInterval,
                motion: CompanionMotion = .pixel) -> AtlasSample {
        let strip: Strip
        switch behavior {
        case .walk: strip = walk[direction & 7]
        case .chill: strip = chill
        case .sleep: strip = sleep
        }
        return strip.sample(elapsed: elapsed, motion: motion)
    }

    private struct Strip: Decodable, Sendable {
        let y, width, height: Int
        let ticks: [Int]

        func valid(for side: CGFloat) -> Bool {
            y > 0 && y <= 16384 && width > 0 && height > 0 && CGFloat(max(width, height)) <= side &&
            !ticks.isEmpty && ticks.count <= 1024 && ticks.allSatisfy { (1...65535).contains($0) }
        }

        /// One transparent pixel of gutter on each edge prevents sampling adjacent poses.
        func rect(_ index: Int) -> CGRect {
            CGRect(x: 1 + index * (width + 2), y: y, width: width, height: height)
        }

        func sample(elapsed: TimeInterval, motion: CompanionMotion) -> AtlasSample {
            let time = elapsed.isFinite ? max(elapsed, 0) : 0
            let duration = Double(ticks.reduce(0, +)) / 60
            var phase = time.truncatingRemainder(dividingBy: duration) * 60
            for (index, count) in ticks.enumerated() {
                if phase < Double(count) {
                    // CanvasWall holds a pose for 65% of its duration before blending.
                    let t = motion == .smooth && ticks.count > 1 ? max((phase / Double(count) - 0.65) / 0.35, 0) : 0
                    return AtlasSample(current: rect(index), next: rect((index + 1) % ticks.count),
                                       blend: t * t * (3 - 2 * t))
                }
                phase -= Double(count)
            }
            return AtlasSample(current: rect(0), next: rect(0), blend: 0)
        }
    }
}
