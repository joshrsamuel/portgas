import AppKit
import PortgasCore
import SwiftUI

/// The icon for a server with no app of its own: lit and finished like a macOS app icon, but round,
/// so a server never reads as an app. A disc, softly lit from above, with the symbol raised off it.
/// Light appearance: a pale tile in the identity's tone and a deep, tinted symbol.
/// Dark appearance: a deep tile in the tone and a pale symbol tinted with it, like coloured metal.
struct ServerIcon: View {
    let color: IconColor
    let symbol: String
    var size: CGFloat = Metrics.iconSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let tone = color.tone
        let dark = scheme == .dark
        // A touch smaller than the square, so a disc carries the same visual weight as an app icon beside it.
        let tile = size * 0.92
        let shape = Circle()
        let disc = color.disc(dark: dark, increasedContrast: contrast == .increased)
        let tileFill = disc.tile.map(\.color)
        let ink = disc.ink.map(\.color)
        let glyph = Image(systemName: symbol).font(.system(size: tile * 0.46, weight: .semibold))

        ZStack {
            shape.fill(LinearGradient(colors: tileFill, startPoint: .top, endPoint: .bottom))
            // A lit top edge fading out down the sides.
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.22 : 0.25), .white.opacity(0)],
                                              startPoint: .top, endPoint: .center),
                               lineWidth: 0.75)
            glyph
                .foregroundStyle(LinearGradient(colors: ink, startPoint: .top, endPoint: .bottom))
                // The light catching the symbol's top edge...
                .overlay {
                    glyph.foregroundStyle(.white.opacity(dark ? 0.9 : 0.45))
                        .mask {
                            glyph.overlay { glyph.offset(y: 0.6).blendMode(.destinationOut) }
                                .compositingGroup()
                        }
                }
                // ...and its shadow on the tile, which lifts it off.
                .shadow(color: dark ? .black.opacity(0.55) : tone.mixed(with: .black, by: 0.6).opacity(0.3),
                        radius: 0.8, y: 0.7)
        }
        .frame(width: tile, height: tile)
        .overlay { shape.strokeBorder(Color.black.opacity(dark ? 0.5 : 0.06), lineWidth: 0.5) }
        .shadow(color: .black.opacity(dark ? 0.2 : 0.12), radius: 1, y: 0.5)
        .frame(width: size, height: size)
    }
}

/// A disc's two gradients, top to bottom. Shared with the Color menu's swatches, so what you pick
/// is what the icon turns into.
struct DiscColors {
    let tile: [RGB]
    let ink: [RGB]
}

extension IconColor {
    /// Light appearance: a pale tile in the tone and a deep, tinted symbol.
    /// Dark appearance: a deep tile in the tone and a pale symbol tinted with it.
    func disc(dark: Bool, increasedContrast: Bool) -> DiscColors {
        let tone = self.tone
        if dark {
            let charcoal = RGB(red: 0.17, green: 0.17, blue: 0.18)
            return DiscColors(
                tile: [charcoal.blend(with: tone, by: 0.42), RGB(red: 0.1, green: 0.1, blue: 0.11).blend(with: tone, by: 0.28)],
                ink: [tone.blend(with: .white, by: 0.72), tone.blend(with: .white, by: 0.38)])
        }
        return DiscColors(
            tile: [tone.blend(with: .white, by: 0.74), tone.blend(with: .white, by: 0.52)],
            ink: [tone.blend(with: .black, by: increasedContrast ? 0.6 : 0.4),
                  tone.blend(with: .black, by: increasedContrast ? 0.75 : 0.58)])
    }

    /// Nine colours after Apple Health's, a little lighter: seven of its hues, plus a yellow and a pink
    /// in the same family to fill the widest gaps around the wheel. Chroma raised 20% in OKLCH, so each
    /// hue gains the same perceived saturation.
    var tone: RGB {
        switch self {
        case .green: RGB(hex: 0xA5D55E)
        case .yellow: RGB(hex: 0xFDC92C)
        case .orange: RGB(hex: 0xFF844A)
        case .red: RGB(hex: 0xFF6178)
        case .pink: RGB(hex: 0xFC67B4)
        case .magenta: RGB(hex: 0xD862F1)
        case .indigo: RGB(hex: 0x837CFF)
        case .blue: RGB(hex: 0x4CA6FF)
        case .teal: RGB(hex: 0x67D6CA)
        }
    }
}

/// An sRGB colour that can be mixed toward another, for the icon's light and shade.
struct RGB {
    let red, green, blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    static let white = RGB(red: 1, green: 1, blue: 1)
    static let black = RGB(red: 0, green: 0, blue: 0)

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    func blend(with other: RGB, by amount: Double) -> RGB {
        RGB(red: red + (other.red - red) * amount, green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount)
    }

    func mixed(with other: RGB, by amount: Double) -> Color { blend(with: other, by: amount).color }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}
