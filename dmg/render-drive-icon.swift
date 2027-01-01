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
// small top corners, and a grey base that is a separate piece, so round at the ends it is nearly a capsule.
let body = CGRect(x: 152, y: 74, width: 719, height: 876)
let topRadius: CGFloat = 60, bottomRadius: CGFloat = 56
let base = CGRect(x: body.minX, y: 842, width: body.width, height: body.maxY - 842)
let baseTopRadius: CGFloat = 52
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

/// How strong a band is at a distance from the edge: `edge` at the edge, rising to `peak` at `at`, gone by
/// `to`, and (when given) nothing before `from`. Eased both ways, so the band has no hard lines.
func band(edge: CGFloat, peak: CGFloat, at: CGFloat, from: CGFloat = 0, to: CGFloat) -> (CGFloat) -> CGFloat {
    func ease(_ t: CGFloat) -> CGFloat { let t = min(max(t, 0), 1); return t * t * (3 - 2 * t) }
    return { d in
        if d <= at {
            return d < from ? 0 : from > 0 ? peak * ease((d - from) / (at - from)) : edge + (peak - edge) * ease(d / at)
        }
        return peak * (1 - ease((d - at) / (to - at)))
    }
}

/// Lays a colour across the face with a blend mode, its strength sampled every 2 points from `strength`.
func shade(_ context: CGContext, _ mode: CGBlendMode, _ hex: UInt32, _ strength: (CGFloat) -> CGFloat) {
    let distances = Array(stride(from: 0, through: face.width, by: 2))
    context.saveGState()
    context.setBlendMode(mode)
    horizontal(context, gradient(distances.map { rgb(hex, strength($0)) }, distances.map { $0 / face.width }), face)
    context.restoreGState()
}

func drawFace(_ context: CGContext) {
    // A square from the middle of the swirl, so one whole curl sits on the face.
    let side = CGFloat(texture.height) * 0.8
    let crop = CGRect(x: CGFloat(texture.width) * 0.5 - side * 0.55, y: CGFloat(texture.height) * 0.5 - side / 2,
                      width: side, height: side * face.height / face.width)
    drawFilling(texture, crop: crop, in: face, context)

    // The sides curve away, lit from the left: a soft dark band near each edge, deeper on the right, and a
    // soft bright band further in, stronger on the left. The dark is multiplied in a deep red and the light
    // screened in a warm white, so both keep the face's colour instead of greying or washing it out.
    let left = band(edge: 0.18, peak: 0.34, at: 13, to: 34)
    let right = band(edge: 0.2, peak: 0.4, at: 11, to: 34)
    shade(context, .multiply, 0x9E2A10) { d in d < face.width / 2 ? left(d) : right(face.width - d) }
    let leftLight = band(edge: 0, peak: 0.16, at: 44, from: 18, to: 100)
    let rightLight = band(edge: 0, peak: 0.06, at: 56, from: 30, to: 100)
    shade(context, .screen, 0xFFC9A8) { d in d < face.width / 2 ? leftLight(d) : rightLight(face.width - d) }
    // A crisp line of light along the top edge, nothing under it.
    context.setFillColor(rgb(0xFFFFFF, 0.6))
    context.fill(CGRect(x: face.minX, y: face.minY, width: face.width, height: 4))
}

func drawBase(_ context: CGContext, detailed: Bool) {
    let shape = slab(base, top: baseTopRadius, bottom: bottomRadius)
    if detailed {
        // A thin dark line on the face where it meets the base, following the base's curve.
        context.saveGState()
        context.addPath(shape)
        context.setStrokeColor(rgb(0x000000, 0.35))
        context.setLineWidth(6)
        context.strokePath()
        context.restoreGState()
    }
    context.saveGState()
    context.addPath(shape)
    context.clip()
    vertical(context, gradient([rgb(0xDBDBDB), rgb(0xB0B0B0)]), base)
    guard detailed else { context.restoreGState(); return }
    // A one-pixel white line along the base's top edge.
    context.addPath(slab(base.insetBy(dx: 1, dy: 1), top: baseTopRadius - 1, bottom: bottomRadius - 1))
    context.replacePathWithStrokedPath()
    context.clip()
    vertical(context, gradient([rgb(0xFFFFFF), rgb(0xFFFFFF, 0)]), CGRect(x: base.minX, y: base.minY, width: base.width, height: 30))
    context.restoreGState()

    // The status light: a flat white lens.
    let light = CGRect(x: 779, y: 884, width: 38, height: 28)
    context.setFillColor(rgb(0xFDFDFD))
    context.fillEllipse(in: light)
    context.setStrokeColor(rgb(0x000000, 0.12))
    context.setLineWidth(1.5)
    context.strokeEllipse(in: light)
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
    shadow(context, down: 3, blur: 12, rgb(0x000000, 0.35))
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
