// Draws the volume icon: a drive whose face is the flame swirl from the background, over a silver base.
// Writes every iconset size, each drawn at its own size so edges stay sharp.
// Usage: swift dmg/render-drive-icon.swift <texture.png> <out.iconset>
import AppKit

let args = CommandLine.arguments
guard args.count == 3,
      let texture = NSImage(contentsOfFile: args[1])?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write(Data("usage: render-drive-icon.swift <texture.png> <out.iconset>\n".utf8))
    exit(1)
}
let outDir = args[2]

// The design is laid out on a 1024 canvas, y running down.
let body = CGRect(x: 162, y: 92, width: 700, height: 846)
let radius: CGFloat = 92
let baseHeight: CGFloat = 150
let face = CGRect(x: body.minX, y: body.minY, width: body.width, height: body.height - baseHeight)
let base = CGRect(x: body.minX, y: face.maxY, width: body.width, height: baseHeight)

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}
/// Core Graphics measures shadows in device pixels, with y up, whatever the transform: so scale and flip them here.
var pixelScale: CGFloat = 1
func shadow(_ context: CGContext, down: CGFloat, blur: CGFloat, _ color: CGColor) {
    context.setShadow(offset: CGSize(width: 0, height: -down * pixelScale), blur: blur * pixelScale, color: color)
}
func vertical(_ context: CGContext, _ g: CGGradient, _ rect: CGRect) {
    context.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
}

/// Draws `image` upright into `rect` of a y-down context, cropped to fill it.
func drawFilling(_ image: CGImage, crop: CGRect, in rect: CGRect, _ context: CGContext) {
    guard let cropped = image.cropping(to: crop) else { return }
    context.saveGState()
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.interpolationQuality = .high
    context.draw(cropped, in: CGRect(origin: .zero, size: rect.size))
    context.restoreGState()
}

func drawFace(_ context: CGContext) {
    // A square from the middle of the swirl, so one whole curl sits on the face.
    let side = CGFloat(texture.height) * 0.8
    let crop = CGRect(x: CGFloat(texture.width) * 0.5 - side * 0.55, y: CGFloat(texture.height) * 0.5 - side / 2,
                      width: side, height: side * face.height / face.width)
    drawFilling(texture, crop: crop, in: face, context)
    // A gloss over the top of the face.
    vertical(context, gradient([rgb(0xFFFFFF, 0.22), rgb(0xFFFFFF, 0)]),
             CGRect(x: face.minX, y: face.minY, width: face.width, height: face.height * 0.45))
}

func drawBase(_ context: CGContext, detailed: Bool) {
    vertical(context, gradient([rgb(0xF5F5F7), rgb(0xDADBDF), rgb(0xC3C4C9)], [0, 0.55, 1]), base)
    guard detailed else { return }
    // The seam between face and base: a dark line with a bright one under it.
    context.setFillColor(rgb(0x000000, 0.28))
    context.fill(CGRect(x: base.minX, y: base.minY, width: base.width, height: 4))
    context.setFillColor(rgb(0xFFFFFF, 0.9))
    context.fill(CGRect(x: base.minX, y: base.minY + 4, width: base.width, height: 3))
    // The status light, lit orange.
    let light = CGRect(x: base.maxX - 116, y: base.midY - 7, width: 52, height: 16)
    let lightPath = CGPath(roundedRect: light, cornerWidth: 8, cornerHeight: 8, transform: nil)
    context.saveGState()
    shadow(context, down: 0, blur: 18, rgb(0xFF7A2E, 0.9))
    context.setFillColor(rgb(0xFF8A3D))
    context.addPath(lightPath)
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(lightPath)
    context.clip()
    vertical(context, gradient([rgb(0xFFD2A8), rgb(0xFF7A2E)]), light)
    context.restoreGState()
}

func render(pixels: Int) -> CGImage {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(pixels))
    let scale = CGFloat(pixels) / 1024
    pixelScale = scale
    context.scaleBy(x: scale, y: -scale)
    // Fine detail turns to noise at the smallest sizes, where Finder's sidebar and lists show it.
    let detailed = pixels >= 64
    let shape = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // The drop shadow under the whole drive.
    context.saveGState()
    shadow(context, down: 14, blur: 28, rgb(0x000000, 0.32))
    context.setFillColor(rgb(0xC3C4C9))
    context.addPath(shape)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()
    drawFace(context)
    drawBase(context, detailed: detailed)
    context.restoreGState()

    // A fine edge so it holds up on white, with a bright rim along the top.
    context.saveGState()
    context.addPath(shape)
    context.setStrokeColor(rgb(0x000000, 0.18))
    context.setLineWidth(max(3, 1.5 / scale))
    context.strokePath()
    context.restoreGState()
    if detailed {
        context.saveGState()
        context.addPath(CGPath(roundedRect: body.insetBy(dx: 3, dy: 3), cornerWidth: radius - 3, cornerHeight: radius - 3, transform: nil))
        context.replacePathWithStrokedPath()
        context.clip()
        vertical(context, gradient([rgb(0xFFFFFF, 0.55), rgb(0xFFFFFF, 0)]), CGRect(x: body.minX, y: body.minY, width: body.width, height: 120))
        context.restoreGState()
    }
    return context.makeImage()!
}

try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let name = multiplier == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        let rep = NSBitmapImageRep(cgImage: render(pixels: points * multiplier))
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    }
}
