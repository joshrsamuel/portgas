import AppKit

enum FlameIcon {
    /// Something's running: the solid fruit with its swirl cut out.
    @MainActor static let lit = make { context, rect in
        context.addPath(FruitShape.body(in: rect))
        context.fillPath()
        context.setBlendMode(.clear)
        context.setLineWidth(FruitShape.line * rect.width / 100)
        context.addPath(FruitShape.swirl(in: rect))
        context.strokePath()
        context.setBlendMode(.normal)
    }

    /// Nothing running: the same fruit, unlit.
    @MainActor static let unlit = make { context, rect in
        context.setLineWidth(1.3)
        context.addPath(FruitShape.body(in: rect.insetBy(dx: 0.65, dy: 0.65)))
        context.strokePath()
    }

    /// 16 pt template image, so the menu bar tints it for light, dark and wallpaper.
    private static func make(_ draw: @escaping (CGContext, CGRect) -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.black.cgColor)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineJoin(.round)
            context.setLineCap(.round)
            draw(context, rect)
            // Both states share the stem.
            context.setLineWidth(FruitShape.line * rect.width / 100)
            context.addPath(FruitShape.stem(in: rect))
            context.strokePath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Portgas"
        return image
    }
}
