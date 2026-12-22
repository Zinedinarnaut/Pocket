// From the project root, run swift script/prepare_atlas.swift /path/to/CanvasWall
// Only reads CanvasWall's checked-in sheets, roster and XML. No downloads or resampling.
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Roster: Decodable {
    struct Entry: Decodable {
        let dex: Int
        let id: String
        let animations: [String: String]
    }
    let roster: [Entry]
}

struct Strip: Encodable {
    let y, width, height: Int
    let ticks: [Int]
}

struct Atlas: Encodable {
    let side: Int
    let walk: [Strip]
    let chill, sleep: Strip
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

func load(_ url: URL) -> CGContext {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let context = CGContext(data: nil, width: image.width, height: image.height,
                                  bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                  space: space, bitmapInfo: format) else { fatalError("Cannot read \(url.path)") }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return context
}

struct Row {
    let source: CGContext
    let step: Int
    let ticks: [Int]
    let x, y, width, height: Int
    let visible: Int

    // The crop covers every pose in this row so that a lifted foot or shifting tail
    // never changes the anchor between frames. Coordinates are top-left image pixels.
    init(_ source: CGContext, row: Int, step: Int, height: Int, ticks: [Int]) {
        self.source = source
        self.step = step
        self.ticks = ticks
        let bytes = source.data!.assumingMemoryBound(to: UInt8.self)
        var left = step, top = source.height, right = -1, bottom = -1, total = 0
        for i in ticks.indices {
            let previous = total
            for v in (row * height)..<((row + 1) * height) {
                let start = v * source.bytesPerRow + i * step * 4
                for u in 0..<step where bytes[start + u * 4 + 3] != 0 {
                    left = min(left, u)
                    right = max(right, u)
                    top = min(top, v)
                    bottom = max(bottom, v)
                    total += 1
                }
            }
            precondition(total > previous, "Empty source frame")
        }
        x = left
        y = top
        width = right - left + 1
        self.height = bottom - top + 1
        visible = total
    }

    func copy(into sheet: CGContext, at offset: Int) -> Strip {
        // Leave one transparent texel on each side of every frame.
        for i in ticks.indices {
            for v in 0..<height {
                let src = (v + y) * source.bytesPerRow + (x + i * step) * 4
                let dst = (v + offset) * sheet.bytesPerRow + (1 + i * (width + 2)) * 4
                sheet.data!.advanced(by: dst).copyMemory(from: source.data!.advanced(by: src), byteCount: width * 4)
            }
        }
        return Strip(y: offset, width: width, height: height, ticks: ticks)
    }
}

func prepare(_ entry: Roster.Entry, source: URL, output: URL) throws -> Atlas {
    let folder = source.appendingPathComponent(String(format: "Source/sprite/%04d", entry.dex))
    let xml = try XMLDocument(contentsOf: folder.appendingPathComponent("AnimData.xml"))
    let animations = try xml.nodes(forXPath: "/AnimData/Anims/Anim").compactMap { $0 as? XMLElement }
    var rows: [Row] = []
    for (action, count) in [("Walk", 8), ("Idle", 1), ("Sleep", 1)] {
        guard let name = entry.animations[action],
              let node = animations.first(where: { $0.elements(forName: "Name").first?.stringValue == name }),
              let width = node.elements(forName: "FrameWidth").first?.stringValue.flatMap(Int.init),
              let height = node.elements(forName: "FrameHeight").first?.stringValue.flatMap(Int.init) else {
            fatalError("Missing \(entry.id) \(action) metadata")
        }
        let ticks = try node.nodes(forXPath: "Durations/Duration").map { Int($0.stringValue ?? "") ?? 0 }
        let image = load(folder.appendingPathComponent("\(name)-Anim.png"))
        precondition(ticks.allSatisfy { $0 > 0 } && image.width == ticks.count * width &&
                     image.height >= height * count && image.height % height == 0,
                     "Invalid \(entry.id) \(action) dimensions or timing")
        for row in 0..<count {
            rows.append(Row(image, row: row, step: width, height: height, ticks: ticks))
        }
    }
    let side = rows.map { max($0.width, $0.height) }.max()!
    let width = rows.map { ($0.width + 2) * $0.ticks.count }.max()!
    let height = rows.reduce(0) { $0 + $1.height + 2 }
    let sheet = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                          bytesPerRow: width * 4, space: space, bitmapInfo: format)!
    let bytes = sheet.bytesPerRow * height
    memset(sheet.data!, 0, bytes)
    var offset = 1
    let strips = rows.map { row in
        defer { offset += row.height + 2 }
        return row.copy(into: sheet, at: offset)
    }
    let url = output.appendingPathComponent("\(entry.id).png")
    let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, sheet.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(file), "Cannot write \(url.path)")
    let check = load(url)
    precondition(check.width == width && check.height == height && memcmp(check.data!, sheet.data!, bytes) == 0,
                 "Pixels changed during PNG round trip for \(entry.id)")
    let pixels = check.data!.assumingMemoryBound(to: UInt8.self)
    let visible = stride(from: 3, to: bytes, by: 4).reduce(0) { $0 + (pixels[$1] == 0 ? 0 : 1) }
    precondition(visible == rows.reduce(0) { $0 + $1.visible }, "Clipping in \(entry.id)")
    return Atlas(side: side, walk: Array(strips.prefix(8)), chill: strips[8], sleep: strips[9])
}

guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: swift script/prepare_atlas.swift /path/to/CanvasWall-project")
}
let source = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Media/Companions")
let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources")
let sprites = output.appendingPathComponent("Sprites")
let roster = try JSONDecoder().decode(Roster.self, from: Data(contentsOf: source.appendingPathComponent("roster.json")))
try FileManager.default.createDirectory(at: sprites, withIntermediateDirectories: true)
var catalog: [String: Atlas] = [:]
var frames = 0
for entry in roster.roster {
    let atlas = try autoreleasepool { try prepare(entry, source: source, output: sprites) }
    frames += (atlas.walk + [atlas.chill, atlas.sleep]).reduce(0) { $0 + $1.ticks.count }
    precondition(catalog[entry.id] == nil, "Duplicate species \(entry.id)")
    catalog[entry.id] = atlas
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try encoder.encode(catalog).write(to: output.appendingPathComponent("atlas.json"), options: .atomic)
print("Verified \(catalog.count) sheets and \(frames) frames.")
