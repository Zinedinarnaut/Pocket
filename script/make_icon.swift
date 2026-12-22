#!/usr/bin/env swift
import AppKit
import ImageIO
import UniformTypeIdentifiers

// Rebuild the app and status item artwork from the project root with swift script/make_icon.swift.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let files = FileManager.default
let output = root.appendingPathComponent("Resources")
let preview = root.appendingPathComponent(".build/icon-preview.png")
let menu = output.appendingPathComponent("MenuIcon.pdf")
let scratch = files.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
try files.createDirectory(at: output, withIntermediateDirectories: true)
try files.createDirectory(at: preview.deletingLastPathComponent(), withIntermediateDirectories: true)
try files.createDirectory(at: scratch, withIntermediateDirectories: false)
defer { try? files.removeItem(at: scratch) }

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: channels + [alpha])!
}

func canvas(_ width: Int, _ height: Int) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func writePNG(_ image: CGImage, _ url: URL) throws {
    guard let writer = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(writer, image, nil)
    guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
}

func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r), transform: nil)
}

func sparkle(_ x: CGFloat, _ y: CGFloat, _ step: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let quarter = [(0.5, 5.5), (0.5, 3.5), (1.5, 3.5), (1.5, 2.5), (2.5, 2.5),
                   (2.5, 1.5), (3.5, 1.5), (3.5, 0.5), (5.5, 0.5)]
    for turn in 0..<4 {
        for (index, point) in quarter.enumerated() {
            var (px, py) = point
            for _ in 0..<turn { (px, py) = (py, -px) }
            let p = CGPoint(x: x + step * px, y: y + step * py)
            if turn + index == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
    }
    path.closeSubpath()
    return path
}

extension CGContext {
    func scoped(_ body: () -> Void) {
        saveGState()
        body()
        restoreGState()
    }

    func fill(_ shape: CGPath, _ value: Int, _ alpha: CGFloat = 1) {
        setFillColor(color(value, alpha))
        addPath(shape)
        fillPath()
    }

    func line(_ shape: CGPath, _ width: CGFloat, _ value: Int, _ alpha: CGFloat = 1) {
        setStrokeColor(color(value, alpha))
        setLineWidth(width)
        addPath(shape)
        strokePath()
    }

    func inside(_ shape: CGPath, _ body: () -> Void) {
        scoped {
            addPath(shape)
            clip()
            body()
        }
    }

    func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
    }

    func vertical(_ top: CGFloat, _ bottom: CGFloat, _ stops: [(CGFloat, CGColor)]) {
        drawLinearGradient(gradient(stops), start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func radial(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ stops: [(CGFloat, CGColor)]) {
        let center = CGPoint(x: x, y: y)
        drawRadialGradient(gradient(stops), startCenter: center, startRadius: 0, endCenter: center,
                           endRadius: radius, options: .drawsAfterEndLocation)
    }
}

// The tile has smoothly varying curvature like a macOS app mask.
func tile(_ inset: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let radius = 412 - inset
    let inner = radius - 256
    path.move(to: CGPoint(x: 512 + inner, y: 512 + radius))
    for turn in 0..<4 {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            var (a, b) = (x, y)
            for _ in 0..<turn { (a, b) = (b, -a) }
            return CGPoint(x: 512+a, y: 512+b)
        }
        path.addCurve(to: point(radius - 42, radius - 42), control1: point(inner + 123, radius),
                      control2: point(radius - 85, radius))
        path.addCurve(to: point(radius, inner), control1: point(radius, radius - 85),
                      control2: point(radius, inner + 123))
        path.addLine(to: point(radius, -inner))
    }
    path.closeSubpath()
    return path
}

func drawTile(_ c: CGContext) {
    c.scoped {
        c.setShadow(offset: CGSize(width: 0, height: -16), blur: 27, color: color(0x090826, 0.36))
        c.fill(tile(0), 0x18142e)
    }
    c.inside(tile(0)) {
        c.vertical(924, 100, [(0, color(0x8a8fc9)), (0.25, color(0x454770)),
                              (0.75, color(0x141134)), (1, color(0x0e0b25))])
    }
    c.inside(tile(4)) {
        c.vertical(920, 104, [(0, color(0x3a4176)), (0.56, color(0x201e44)), (1, color(0x131128))])
        c.radial(828, 174, 558, [(0, color(0x473588, 0.58)), (1, color(0x453485, 0))])
        c.radial(252, 766, 524, [(0, color(0x7175db, 0.54)), (1, color(0x7175db, 0))])
        c.line(tile(8), 4, 0xb7c1ff, 0.09)
    }
}

func drawOrb(_ c: CGContext) {
    c.translateBy(x: 501, y: 502)
    c.rotate(by: 0.24)
    let outline = circle(0, 0, 282)
    c.scoped {
        c.setShadow(offset: CGSize(width: 4, height: -30), blur: 35, color: color(0x04011a, 0.75))
        c.fill(outline, 0x100e2f)
    }
    c.inside(outline) {
        c.radial(-119, 91, 425, [(0, color(0xfffef6)), (0.62, color(0xfff8ee)),
                                 (0.81, color(0xdad8eb)), (0.93, color(0xa3a3d1)), (1, color(0xebfaff))])
        let red = CGMutablePath()
        red.move(to: CGPoint(x: -297, y: 12))
        red.addCurve(to: CGPoint(x: 297, y: 12), control1: CGPoint(x: -224, y: -57),
                     control2: CGPoint(x: 224, y: -57))
        red.addLine(to: CGPoint(x: 297, y: 297))
        red.addLine(to: CGPoint(x: -297, y: 297))
        red.closeSubpath()
        c.inside(red) {
            c.radial(-122, 125, 403, [(0, color(0xff9362)), (0.39, color(0xff543c)),
                                     (0.75, color(0xee283e)), (0.94, color(0xb6133c)), (1, color(0xf54258))])
            c.radial(0, 0, 282, [(0, color(0xffc880, 0)), (0.91, color(0xffc880, 0)),
                                 (0.99, color(0xffc880, 0.38)), (1, color(0xfff4ba, 0.87))])
        }
        c.line(outline, 9, 0xfff6ef, 0.27)

        let band = CGMutablePath()
        band.move(to: CGPoint(x: -300, y: 31))
        band.addCurve(to: CGPoint(x: 300, y: 31), control1: CGPoint(x: -226, y: -26),
                      control2: CGPoint(x: 226, y: -26))
        band.addLine(to: CGPoint(x: 300, y: -8))
        band.addCurve(to: CGPoint(x: -300, y: -8), control1: CGPoint(x: 226, y: -89),
                      control2: CGPoint(x: -226, y: -89))
        band.closeSubpath()
        c.scoped {
            c.setShadow(offset: CGSize(width: 0, height: -5), blur: 7, color: color(0x14102b, 0.5))
            c.fill(band, 0x151326)
        }
        c.inside(band) {
            c.radial(-140, 10, 420, [(0, color(0x403449)), (0.76, color(0x120e27)), (1, color(0x312446))])
            c.line(band, 8, 0x040720, 0.45)
        }

        // A small glossy sweep is also legible in the 32 pt Dock representation.
        c.setLineCap(.round)
        let glint = CGMutablePath()
        glint.addArc(center: .zero, radius: 225, startAngle: 2.08, endAngle: 2.64, clockwise: false)
        c.line(glint, 29, 0xfff6da, 0.77)
        c.fill(circle(-68, 214, 12), 0xfff4df, 0.75)
    }

    c.translateBy(x: -22, y: -39)
    c.scoped {
        c.setShadow(offset: CGSize(width: 4, height: -13), blur: 13, color: color(0x170827, 0.42))
        c.fill(circle(0, 0, 109), 0x171329)
    }
    c.inside(circle(0, 0, 108)) {
        c.vertical(108, -108, [(0, color(0x564054)), (0.24, color(0x30273d)),
                               (0.87, color(0x15122a)), (1, color(0x322e4d))])
        c.line(circle(0, 0, 106), 5, 0x191327, 0.49)
        c.fill(circle(0, 0, 82), 0x0e0e22)
    }
    c.inside(circle(0, 0, 76)) {
        c.vertical(76, -76, [(0, color(0xfbf8f5)), (0.55, color(0xf7eaf1)), (1, color(0x9492bf))])
    }
    c.inside(circle(-3, 6, 66)) {
        c.radial(-26, 35, 97, [(0, color(0xffffff)), (0.79, color(0xfff8ee)), (1, color(0xe9e6fa))])
    }
}

func drawSparkle(_ c: CGContext) {
    let star = sparkle(741, 715, 16)
    c.scoped {
        c.setShadow(offset: CGSize(width: 0, height: -9), blur: 14, color: color(0x080923, 0.62))
        c.line(star, 26, 0x231c3d)
    }
    c.inside(star) {
        c.vertical(803, 627, [(0, color(0xfff6c8)), (0.42, color(0xffde67)),
                               (0.7, color(0xffad30)), (1, color(0xff763e))])
        c.line(star, 8, 0xfffbd4, 0.5)
    }
}

func icon(_ size: Int) -> CGImage {
    let scale = max(1, 1024 / size)
    let c = canvas(size*scale, size*scale)
    let factor = CGFloat(size*scale)/1024
    c.scaleBy(x: factor, y: factor)
    drawTile(c)
    c.scoped { drawOrb(c) }
    drawSparkle(c)
    guard scale > 1 else { return c.makeImage()! }
    let result = canvas(size, size)
    result.interpolationQuality = .high
    result.draw(c.makeImage()!, in: CGRect(x: 0, y: 0, width: size, height: size))
    return result.makeImage()!
}

// Negative space survives the menu bar tint on either appearance.
func drawMenu(_ c: CGContext) {
    let ball = circle(8, 8, 7.5)
    let button = circle(8, 7, 3.35)
    let star = CGMutablePath()
    star.move(to: CGPoint(x: 14.5, y: 18))
    star.addCurve(to: CGPoint(x: 18, y: 14.5), control1: CGPoint(x: 15.3, y: 15.5),
                  control2: CGPoint(x: 15.5, y: 15.3))
    star.addCurve(to: CGPoint(x: 14.5, y: 11), control1: CGPoint(x: 15.5, y: 13.7),
                  control2: CGPoint(x: 15.3, y: 13.5))
    star.addCurve(to: CGPoint(x: 11, y: 14.5), control1: CGPoint(x: 13.7, y: 13.5),
                  control2: CGPoint(x: 13.5, y: 13.7))
    star.addCurve(to: CGPoint(x: 14.5, y: 18), control1: CGPoint(x: 13.5, y: 15.3),
                  control2: CGPoint(x: 13.7, y: 15.5))
    star.closeSubpath()

    c.scoped {
        c.addPath(ball)
        c.clip()
        c.addPath(ball)
        c.addPath(circle(8, 7, 2.7))
        c.clip(using: .evenOdd)
        c.addPath(ball)
        c.addPath(circle(14.5, 14.5, 4.2))
        c.clip(using: .evenOdd)
        let band = CGMutablePath()
        band.move(to: CGPoint(x: -1, y: 6.5))
        band.addQuadCurve(to: CGPoint(x: 17, y: 10.5), control: CGPoint(x: 8, y: 3.5))
        band.addLine(to: CGPoint(x: 17, y: 12))
        band.addQuadCurve(to: CGPoint(x: -1, y: 8), control: CGPoint(x: 8, y: 5.2))
        band.closeSubpath()
        c.addPath(ball)
        c.addPath(band)
        c.clip(using: .evenOdd)
        c.fill(ball, 0)
    }
    c.addPath(button)
    c.addPath(circle(8, 7, 1.9))
    c.setFillColor(color(0))
    c.drawPath(using: .eoFill)
    c.fill(star, 0)
}

var box = CGRect(x: 0, y: 0, width: 18, height: 18)
if let c = CGContext(menu as CFURL, mediaBox: &box, nil) {
    c.beginPDFPage(nil)
    drawMenu(c)
    c.endPDFPage()
    c.closePDF()
} else { throw CocoaError(.fileWriteUnknown) }

let proof = canvas(1360, 1024)
proof.setFillColor(color(0xeceeef))
proof.fill(CGRect(x: 0, y: 0, width: 1360, height: 1024))
for (size, x, y) in [(1024, 0, 0), (256, 1056, 724), (128, 1056, 552),
                    (64, 1208, 598), (32, 1208, 554), (16, 1256, 560)] {
    let image = icon(size)
    proof.draw(image, in: CGRect(x: x, y: y, width: size, height: size))
    if size != 1024 {
        try writePNG(image, scratch.appendingPathComponent("icon_\(size)x\(size).png"))
    }
    if size != 16 {
        try writePNG(image, scratch.appendingPathComponent("icon_\(size/2)x\(size/2)@2x.png"))
    }
}
let large = icon(512)
try writePNG(large, scratch.appendingPathComponent("icon_512x512.png"))
try writePNG(large, scratch.appendingPathComponent("icon_256x256@2x.png"))
guard let pdf = CGPDFDocument(menu as CFURL), let page = pdf.page(at: 1) else { throw CocoaError(.fileReadCorruptFile) }
for (scale, y) in [(12, 278), (2, 186), (1, 142)] {
    proof.scoped {
        proof.translateBy(x: 1068, y: CGFloat(y))
        proof.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        proof.drawPDFPage(page)
    }
}
try writePNG(proof.makeImage()!, preview)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", "-o", output.appendingPathComponent("Pocket.icns").path, scratch.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
