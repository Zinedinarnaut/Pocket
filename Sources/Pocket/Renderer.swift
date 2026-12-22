import AppKit
import Metal
import QuartzCore

enum PocketError: LocalizedError {
    case missing(String)
    var errorDescription: String? {
        switch self {
        case .missing(let item): "Couldn’t load \(item)."
        }
    }
}

/// Shared with Shaders/Pocket.metal. All coordinates are top-down drawable pixels.
struct Uniforms: Equatable {
    var viewport: SIMD4<Float>
    var destination: SIMD4<Float>
    var frames: SIMD4<Float>
    var pose: SIMD4<Float>
    var effects: SIMD4<Float>
    var greeting: SIMD4<Float> = .zero

    init(drawable: CGSize, sheet: SpriteSheet, behavior: CompanionBehavior, direction: Int,
         elapsed: Double, motion: CompanionMotion, size: CGFloat, baseline: CGFloat,
         scene: Landscape?, tapAge: Double, reduced: Bool, notch: Bool = false, centerX: CGFloat? = nil,
         reaction: GreetingReaction? = nil) {
        let sample = sheet.atlas.sample(behavior, direction: direction, elapsed: reduced ? 0 : elapsed, motion: motion)
        let rect = sample.current
        let time = reduced ? 0 : elapsed.truncatingRemainder(dividingBy: 3600)
        let reacting = (0..<1.05).contains(tapAge)
        var hop = reacting && !reduced && !notch ? max(0, sin(tapAge * .pi / 0.37)) * 0.115 * max(0, 1 - tapAge * 1.8) : 0
        if let reaction, !reacting, !reduced, !notch, behavior != .sleep, (0...1).contains(reaction.progress) {
            greeting = SIMD4(Float(reaction.symbol.rawValue), Float(reaction.progress), 0, 0)
            // A short ballistic hop lands before the symbol drifts away.
            let flight = min(1, reaction.progress / 0.42)
            hop = 0.08 * 4 * flight * (1 - flight)
        }
        let sleeping = behavior == .sleep && !reduced
        // Leave the preview legible even when one species has a much larger walking pose.
        let scale = size / (scene == nil ? sheet.atlas.side : max(rect.width, rect.height))
        let width = (scale * rect.width).rounded()
        let height = (scale * rect.height).rounded()
        let age: Double = reacting ? (reduced ? 0.38 : tapAge) : -1
        viewport = SIMD4(Float(drawable.width), Float(drawable.height),
                         scene != nil || sleeping ? Float(time) : 0, Float(scene?.rawValue ?? (notch ? -2 : -1)))
        destination = SIMD4(Float(((centerX ?? drawable.width / 2) - width / 2).rounded()),
                            Float((baseline - height - hop * size).rounded()), Float(width), Float(height))
        frames = SIMD4(Float(rect.minX), Float(rect.minY), Float(sample.next.minX), Float(sample.next.minY))
        pose = SIMD4(Float(rect.width), Float(rect.height), Float(sample.blend), Float(age))
        effects = SIMD4(Float(baseline), Float(size), sleeping ? 1 : 0, Float(0.38 - hop * 1.5))
    }
}

struct PartyPose {
    let sheet: SpriteSheet
    let behavior: CompanionBehavior
    let direction: Int
    let elapsed: Double
    let motion: CompanionMotion
    let tapAge: Double
    var reaction: GreetingReaction? = nil
}

private struct SpriteDraw: Equatable {
    let sheet: SpriteSheet
    let uniforms: Uniforms
    let columns: Range<Int>

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sheet === rhs.sheet && lhs.uniforms == rhs.uniforms && lhs.columns == rhs.columns
    }
}

final class SpriteSheet {
    let pokemon: PokemonCompanion
    let atlas: SpriteAtlas
    let texture: MTLTexture
    private let pixels: [UInt8]

    init(pokemon: PokemonCompanion, device: MTLDevice) throws {
        guard let atlas = SpriteAtlas.forPokemon(pokemon),
              let source = CGImageSourceCreateWithURL(SpriteAtlas.url(for: pokemon) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw PocketError.missing(pokemon.name)
        }
        self.pokemon = pokemon
        self.atlas = atlas
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw PocketError.missing("Metal texture")
        }
        texture.label = pokemon.name
        try bytes.withUnsafeMutableBytes { buffer in
            guard let address = buffer.baseAddress,
                  let ctx = CGContext(data: address, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw PocketError.missing("sprite pixels") }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: address, bytesPerRow: w * 4)
        }
        self.texture = texture
        pixels = bytes
    }

    /// Use the same source coordinates as the fragment shader. Pass clicks
    /// through the transparent margins, even between ears or under a tail.
    func contains(_ p: CGPoint, uniforms u: Uniforms) -> Bool {
        let x = (Float(p.x) - u.destination.x) / u.destination.z
        let y = (Float(p.y) - u.destination.y) / u.destination.w
        guard x >= 0, y >= 0, x < 1, y < 1 else { return false }
        func opaque(_ ox: Float, _ oy: Float) -> Bool {
            let col = Int(ox) + Int(x * u.pose.x), row = Int(oy) + Int(y * u.pose.y)
            return col < texture.width && row < texture.height && pixels[(row * texture.width + col) * 4 + 3] > 0
        }
        return opaque(u.frames.x, u.frames.y) || (u.pose.z > 0 && opaque(u.frames.z, u.frames.w))
    }
}

final class MetalRenderer {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let url = Bundle.main.url(forResource: "default", withExtension: "metallib") else {
            throw PocketError.missing("Metal or the Pocket shader library")
        }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(URL: url)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "Pocket · Sprite compositor"
        descriptor.vertexFunction = library.makeFunction(name: "cover")
        descriptor.fragmentFunction = library.makeFunction(name: "composite")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    func sheet(_ pokemon: PokemonCompanion) throws -> SpriteSheet {
        try SpriteSheet(pokemon: pokemon, device: device)
    }

    func encode(to texture: MTLTexture, sheet: SpriteSheet, uniforms: Uniforms) -> MTLCommandBuffer? {
        encode(to: texture, draws: [SpriteDraw(sheet: sheet, uniforms: uniforms, columns: 0..<texture.width)])
    }

    fileprivate func encode(to texture: MTLTexture, draws: [SpriteDraw]) -> MTLCommandBuffer? {
        guard var skyTime = draws.first?.uniforms.viewport.z else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return nil }
        encoder.setRenderPipelineState(pipeline)
        // Disjoint strips cover the drawable exactly once in one render pass.
        // Share the landscape clock across strips while each pet keeps its own timing.
        encoder.setFragmentBytes(&skyTime, length: MemoryLayout<Float>.stride, index: 1)
        for draw in draws {
            var parameters = draw.uniforms
            encoder.setScissorRect(MTLScissorRect(x: draw.columns.lowerBound, y: 0,
                                                  width: draw.columns.count, height: texture.height))
            encoder.setFragmentBytes(&parameters, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.setFragmentTexture(draw.sheet.texture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
        return buffer
    }
}

@MainActor
final class SpriteView: NSView {
    private let metalLayer = CAMetalLayer()
    private let renderer: MetalRenderer
    private(set) var frameData: Uniforms?
    private var previousDraws: [SpriteDraw] = []
    var lastDraw: CFTimeInterval = 0
    var down: ((CGPoint) -> Void)?
    var doubleClick: (() -> Void)?
    var drag: ((CGPoint) -> Void)?
    var up: (() -> Void)?
    var rightClick: ((NSEvent) -> Void)?

    init(renderer: MetalRenderer, frame: CGRect = .zero) {
        self.renderer = renderer
        super.init(frame: frame)
        metalLayer.device = renderer.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.backgroundColor = NSColor.clear.cgColor
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer = metalLayer
        wantsLayer = true
    }

    var drawableSize: CGSize {
        let scale = window?.backingScaleFactor ?? 2
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if size != metalLayer.drawableSize && size.width > 0 && size.height > 0 {
            metalLayer.contentsScale = scale
            metalLayer.drawableSize = size
        }
        return size
    }

    required init(coder: NSCoder) { fatalError("Use init(renderer:)") }
    override var isOpaque: Bool { false }

    func invalidateFrame() {
        previousDraws.removeAll()
        frameData = nil
    }

    func render(sheet: SpriteSheet, frame: Uniforms) {
        let draw = SpriteDraw(sheet: sheet, uniforms: frame, columns: 0..<Int(frame.viewport.x))
        present([draw], selectedIndex: 0)
    }

    /// Normalised x coordinates for drawing and hit testing, in party order.
    nonisolated static func partyCenters(count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        let spacing = min(0.30, 0.96 / CGFloat(count))
        let midpoint = CGFloat(count - 1) / 2
        return (0..<count).map { 0.5 + (CGFloat($0) - midpoint) * spacing }
    }

    func renderParty(_ members: [PartyPose], selected: PokemonCompanion, scene: Landscape, reduced: Bool) {
        guard !members.isEmpty, window?.isVisible == true, !isHiddenOrHasHiddenAncestor else { return }
        let pixels = drawableSize
        guard pixels.width >= CGFloat(members.count), pixels.height > 0 else { return }
        let centers = Self.partyCenters(count: members.count)
        let focus = members.firstIndex { $0.sheet.pokemon == selected } ?? 0
        let spacing = centers.count == 1 ? 1 : centers[1] - centers[0]
        // Include the full shadow in the slot. A solo pet retains its original framing.
        let size = min(pixels.height * 0.47, pixels.width * spacing * 0.90)
        var left = 0
        var draws: [SpriteDraw] = []
        draws.reserveCapacity(members.count)
        for (i, pet) in members.enumerated() {
            let right = i == centers.count - 1 ? Int(pixels.width)
                : Int(((centers[i] + centers[i + 1]) * pixels.width / 2).rounded())
            let ground: CGFloat = centers.count == 1 ? 0.84 : (i == focus ? 0.86 : 0.815)
            let frame = Uniforms(drawable: pixels, sheet: pet.sheet, behavior: pet.behavior, direction: pet.direction,
                                 elapsed: pet.elapsed, motion: pet.motion, size: i == focus ? size : size * 0.81,
                                 baseline: pixels.height * ground, scene: scene, tapAge: pet.tapAge,
                                 reduced: reduced, centerX: pixels.width * centers[i], reaction: pet.reaction)
            draws.append(SpriteDraw(sheet: pet.sheet, uniforms: frame, columns: left..<right))
            left = right
        }
        present(draws, selectedIndex: focus)
    }

    private func present(_ draws: [SpriteDraw], selectedIndex: Int) {
        guard draws != previousDraws else { return }
        guard let drawable = metalLayer.nextDrawable(),
              let buffer = renderer.encode(to: drawable.texture, draws: draws) else { return }
        buffer.present(drawable)
        buffer.commit()
        previousDraws = draws
        frameData = draws[selectedIndex].uniforms
        lastDraw = CACurrentMediaTime()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightClick?(event) }
        else if event.clickCount == 2 { doubleClick?() }
        else { down?(NSEvent.mouseLocation) }
    }
    override func mouseDragged(with event: NSEvent) { drag?(NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { up?() }
    override func rightMouseDown(with event: NSEvent) { rightClick?(event) }
}
