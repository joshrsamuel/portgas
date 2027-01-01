// Draws the arrow onto the swirl and writes the two sizes Finder wants.
// Usage: swift dmg/render-background.swift <source.png> <arrow.png> <out-dir>
// Layout is in window points: 660 x 400. The icons themselves are Finder's, placed by settings.py.
import AppKit

let args = CommandLine.arguments
guard args.count == 4, let source = NSImage(contentsOfFile: args[1]),
      let cgSource = source.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let arrow = NSImage(contentsOfFile: args[2]),
      let cgArrow = arrow.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write(Data("usage: render-background.swift <source.png> <arrow.png> <out-dir>\n".utf8))
    exit(1)
}

let window = CGSize(width: 660, height: 400)
// The arrow art is drawn at 4x, so its size in points is its pixel size over 4.
// Level with the icons' centres, which settings.py puts 15 pt above the middle.
let arrowCenter = CGPoint(x: 330, y: 185)
let arrowSize = CGSize(width: CGFloat(cgArrow.width) / 4, height: CGFloat(cgArrow.height) / 4)
// Finder draws file names in its own colour (black in Light mode), so each name gets a glass pill.
// 116 pt icons centred at y = 185, so the names sit just below y = 243.
let labelPills = [174, 486].map { CGRect(x: CGFloat($0) - 58, y: 247, width: 116, height: 26) }

/// A frosted-glass capsule: a see-through white gradient, a bright rim and a soft shadow.
func drawGlassPill(_ rect: CGRect, in context: CGContext) {
    let radius = rect.height / 2
    let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 2), blur: 10, color: NSColor.black.withAlphaComponent(0.18).cgColor)
    context.setFillColor(NSColor.white.withAlphaComponent(0.5).cgColor)
    context.addPath(shape)
    context.fillPath()
    context.restoreGState()

    // Brighter at the top, clearer at the bottom.
    context.saveGState()
    context.addPath(shape)
    context.clip()
    let colors = [NSColor.white.withAlphaComponent(0.85).cgColor, NSColor.white.withAlphaComponent(0.4).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
    context.restoreGState()

    // A thin bright rim, strongest along the top edge.
    context.saveGState()
    context.addPath(shape)
    context.replacePathWithStrokedPath()
    context.clip()
    context.setLineWidth(1)
    let rim = [NSColor.white.withAlphaComponent(0.95).cgColor, NSColor.white.withAlphaComponent(0.25).cgColor] as CFArray
    let rimGradient = CGGradient(colorsSpace: space, colors: rim, locations: [0, 1])!
    context.drawLinearGradient(rimGradient, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
    context.restoreGState()
}

func render(scale: Int, to file: String) {
    let width = Int(window.width) * scale, height = Int(window.height) * scale
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.interpolationQuality = .high
    context.draw(cgSource, in: CGRect(x: 0, y: 0, width: width, height: height))

    // Flip so y runs down, like the window.
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))

    for pill in labelPills { drawGlassPill(pill, in: context) }

    context.saveGState()
    context.setShadow(offset: .zero, blur: 0)
    // CGContext draws images upright in a y-up space, so undo the flip around the arrow.
    let rect = CGRect(x: arrowCenter.x - arrowSize.width / 2, y: arrowCenter.y - arrowSize.height / 2,
                      width: arrowSize.width, height: arrowSize.height)
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(cgArrow, in: CGRect(origin: .zero, size: rect.size))
    context.restoreGState()

    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
}

let out = args[3]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
render(scale: 1, to: out + "/background.png")
render(scale: 2, to: out + "/background@2x.png")
