// Draws the volume icon: a drive in the shape of macOS's own, its face the flame swirl from the background.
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

// The design is laid out on a 1024 canvas, y running down, in the proportions of macOS's own drive icons:
// small top corners, and a grey base that is a separate piece with its own rounded top corners.
let body = CGRect(x: 152, y: 72, width: 718, height: 882)
let topRadius: CGFloat = 50, bottomRadius: CGFloat = 56
let base = CGRect(x: body.minX, y: 846, width: body.width, height: body.maxY - 846)
let baseTopRadius: CGFloat = 34
// The face runs on behind the base, so it shows past the base's rounded top corners.
let face = CGRect(x: body.minX, y: body.minY, width: body.width, height: base.minY + baseTopRadius - body.minY)

/// A rectangle with one radius for its top corners and another for its bottom ones.
func slab(_ rect: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: rect.minX, y: rect.midY))
    path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.midX, y: rect.minY), radius: top)
    path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.midY), radius: top)
    path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.midX, y: rect.maxY), radius: bottom)
    path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.midY), radius: bottom)
    path.closeSubpath()
    return path
}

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
func horizontal(_ context: CGContext, _ g: CGGradient, _ rect: CGRect) {
    context.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: rect.midY), end: CGPoint(x: rect.maxX, y: rect.midY), options: [])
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

    // The sides curve away: a dark edge, then a bright band where the curve catches the light.
    let clear = rgb(0xFFFFFF, 0)
    horizontal(context, gradient(
        [rgb(0x000000, 0.16), rgb(0x000000, 0.18), rgb(0xFFFFFF, 0.26), clear, clear, rgb(0xFFFFFF, 0.26), rgb(0x000000, 0.18), rgb(0x000000, 0.12)],
        [0, 0.014, 0.055, 0.11, 0.89, 0.945, 0.986, 1]), face)
    // A bright lip along the top, and the face darkening where it meets the base.
    vertical(context, gradient([rgb(0xFFFFFF, 0.35), clear]), CGRect(x: face.minX, y: face.minY, width: face.width, height: 34))
    vertical(context, gradient([rgb(0x000000, 0), rgb(0x000000, 0.2)]), CGRect(x: face.minX, y: base.minY - 40, width: face.width, height: 40))
}

func drawBase(_ context: CGContext, detailed: Bool) {
    let shape = slab(base, top: baseTopRadius, bottom: bottomRadius)
    context.saveGState()
    context.addPath(shape)
    context.clip()
    vertical(context, gradient([rgb(0xDCDCDE), rgb(0xC9C9CC), rgb(0xB2B2B6)], [0, 0.4, 1]), base)
    context.restoreGState()
    guard detailed else { return }

    // A dark seam against the face, and a bright rim just inside it along the top edge.
    context.saveGState()
    context.addPath(shape)
    context.setStrokeColor(rgb(0x000000, 0.35))
    context.setLineWidth(3)
    context.strokePath()
    context.addPath(slab(base.insetBy(dx: 3, dy: 3), top: baseTopRadius - 3, bottom: bottomRadius - 3))
    context.replacePathWithStrokedPath()
    context.clip()
    vertical(context, gradient([rgb(0xFFFFFF, 0.9), rgb(0xFFFFFF, 0)]), CGRect(x: base.minX, y: base.minY, width: base.width, height: 40))
    context.restoreGState()

    // The status light: a small white lens set into the base.
    let light = CGRect(x: 772, y: base.midY - 10, width: 36, height: 22)
    context.saveGState()
    context.setFillColor(rgb(0x000000, 0.3))
    context.fillEllipse(in: light.insetBy(dx: -2.5, dy: -2.5))
    context.addEllipse(in: light)
    context.clip()
    vertical(context, gradient([rgb(0xFFFFFF), rgb(0xE9E9EC)]), light)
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
    let shape = slab(body, top: topRadius, bottom: bottomRadius)

    // A soft shadow under the drive.
    context.saveGState()
    shadow(context, down: 6, blur: 14, rgb(0x000000, 0.28))
    context.setFillColor(rgb(0xB2B2B6))
    context.addPath(shape)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()
    drawFace(context)
    drawBase(context, detailed: detailed)
    context.restoreGState()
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
