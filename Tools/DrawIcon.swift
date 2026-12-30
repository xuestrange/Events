// Run from the project root with xcrun --sdk macosx swift Tools/DrawIcon.swift.
import CoreGraphics
import Foundation
import ImageIO

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    let components = [16, 8, 0].map { CGFloat(rgb >> $0 & 255) / 255 }
    return CGColor(colorSpace: space, components: components + [alpha])!
}

func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGPath {
    let radius = min(width, height) / 2
    return CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
                  cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// The corners ease into straight sides. All coordinates use a 1024 pt, y-up canvas.
func page(_ bottom: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 400, y: bottom))
    for (x, y, a, b) in [(924.0, bottom, 1.0, 0.0), (924, 924, 0, 1),
                         (100, 924, -1, 0), (100, bottom, 0, -1)] {
        func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            CGPoint(x: x + a * u - b * v, y: y + b * u + a * v)
        }
        path.addLine(to: point(-300, 0))
        path.addCurve(to: point(-84, 31), control1: point(-194, 0), control2: point(-134, 1))
        path.addCurve(to: point(-31, 84), control1: point(-62, 44), control2: point(-44, 62))
        path.addCurve(to: point(0, 300), control1: point(-1, 134), control2: point(0, 194))
    }
    path.closeSubpath()
    return path
}

func render(_ size: Int, to url: URL) throws {
    let scale = CGFloat(size) / 1024
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: scale, y: scale)

    func fill(_ path: CGPath, _ rgb: Int, shadow: CGFloat = 0, blur: CGFloat = 0) {
        ctx.saveGState()
        if blur > 0 {
            ctx.setShadow(offset: CGSize(width: 0, height: -shadow * scale), blur: blur * scale,
                          color: color(0x282032, 0.32))
        }
        ctx.addPath(path)
        ctx.setFillColor(color(rgb))
        ctx.fillPath()
        ctx.restoreGState()
    }

    func shade(_ path: CGPath, _ colors: [Int], across: Bool = false) {
        let rect = path.boundingBox
        let start = CGPoint(x: rect.minX, y: rect.maxY)
        let end = CGPoint(x: across ? rect.maxX : rect.minX, y: across ? rect.maxY : rect.minY)
        let gradient = CGGradient(colorsSpace: space, colors: colors.map { color($0) } as CFArray, locations: nil)!
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.drawLinearGradient(gradient, start: start, end: end, options: [])
        ctx.restoreGState()
    }

    // Stacked paper with a soft contact shadow.
    fill(page(100), 0xbdbcc1, shadow: 17, blur: 34)
    fill(page(105), 0xe4e2e3)
    fill(page(118), 0xceccd0)
    let sheet = page(123)
    shade(sheet, [0xf8f6f4, 0xfffefa, 0xf6f4f2])
    ctx.saveGState()
    ctx.addPath(sheet)
    ctx.clip()
    shade(pill(100, 694, 824, 1).copy()!, [0xa63226, 0x82281f])
    let band = CGPath(rect: CGRect(x: 100, y: 695, width: 824, height: 229), transform: nil)
    fill(band, 0xe53d30, shadow: 4, blur: 11)
    shade(band, [0xff6a4d, 0xff4c3d, 0xe82e23])
    ctx.addPath(sheet)
    ctx.setStrokeColor(color(0xffffff, 0.38))
    ctx.setLineWidth(9)
    ctx.strokePath()
    ctx.restoreGState()

    // Polished metal bindings.
    for x: CGFloat in [320, 704] {
        shade(pill(x - 48, 748, 96, 96), [0x9b201a, 0xff8270])
        fill(pill(x - 43, 753, 86, 86), 0x7d1918)
        let ring = pill(x - 31, 772, 62, 172)
        fill(ring, 0x777884, shadow: 8, blur: 12)
        shade(ring, [0xa4a6af, 0xf0f1f6, 0xffffff, 0xb0b2bd, 0x858894], across: true)
        shade(pill(x - 27, 778, 54, 163), [0xffffff, 0xf1f3f9, 0xc4c7ce])
    }

    // An agenda rail, visible as a simple three-row list even at 16 pt.
    fill(pill(266, 260, 22, 308), 0xdedee5)
    for (y, length, colors) in [(566.0, 412.0, [0x7374ff, 0x4a4bd6]),
                                (413, 282, [0x19c6ad, 0x009889]),
                                (260, 357, [0xffad32, 0xf57b14])] {
        shade(pill(228, y - 49, 98, 98), colors)
        shade(pill(384, y - 37, length, 74), colors)
    }

    guard let image = ctx.makeImage(),
          let png = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(png, image, nil)
    guard CGImageDestinationFinalize(png) else { throw CocoaError(.fileWriteUnknown) }
}

let files = FileManager.default
let iconset = files.temporaryDirectory.appendingPathComponent("\(UUID()).iconset")
try files.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? files.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x.png" : ".png")
        try render(points * scale, to: iconset.appendingPathComponent(name))
    }
}
let converter = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: [
    "-c", "icns", "-o", "Resources/AppIcon.icns", iconset.path,
])
converter.waitUntilExit()
exit(converter.terminationStatus)
