import AppKit

enum FlameIcon {
    /// Something's running: the fruit at full strength.
    @MainActor static let lit = make(alpha: 1)

    /// Nothing running: the same fruit, dimmed.
    @MainActor static let unlit = make(alpha: 0.4)

    /// 16 pt tall template image, so the menu bar tints it for light, dark and wallpaper.
    private static func make(alpha: CGFloat) -> NSImage {
        let size = NSSize(width: 16 * FruitShape.aspect, height: 16)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.black.withAlphaComponent(alpha).cgColor)
            context.addPath(FruitShape.glyph(in: rect))
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Portgas"
        return image
    }
}
