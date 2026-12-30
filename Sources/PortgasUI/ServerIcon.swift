import SwiftUI

/// The icon for a server with no app of its own: lit and finished like a macOS app icon, but round,
/// so a server never reads as an app. A disc, softly lit from above, with the symbol raised off it.
/// Light appearance: a pale tile in the identity's tone and a deep, tinted symbol.
/// Dark appearance: a deep tile in the tone and a pale symbol tinted with it, like coloured metal.
struct ServerIcon: View {
    let identity: String
    let symbol: String
    var size: CGFloat = Metrics.iconSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let tone = Self.tone(for: identity)
        let dark = scheme == .dark
        // A touch smaller than the square, so a disc carries the same visual weight as an app icon beside it.
        let tile = size * 0.92
        let shape = Circle()
        let charcoal = RGB(red: 0.17, green: 0.17, blue: 0.18)

        let tileFill = dark
            ? [charcoal.mixed(with: tone, by: 0.42), RGB(red: 0.1, green: 0.1, blue: 0.11).mixed(with: tone, by: 0.28)]
            : [tone.mixed(with: .white, by: 0.74), tone.mixed(with: .white, by: 0.52)]
        let ink = dark
            ? [tone.mixed(with: .white, by: 0.72), tone.mixed(with: .white, by: 0.38)]
            : [tone.mixed(with: .black, by: contrast == .increased ? 0.6 : 0.4),
               tone.mixed(with: .black, by: contrast == .increased ? 0.75 : 0.58)]
        let glyph = Image(systemName: symbol).font(.system(size: tile * 0.46, weight: .semibold))

        ZStack {
            shape.fill(LinearGradient(colors: tileFill, startPoint: .top, endPoint: .bottom))
            // A lit top edge fading out down the sides.
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.22 : 0.9), .white.opacity(0)],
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
        .shadow(color: .black.opacity(dark ? 0.35 : 0.12), radius: 1, y: 0.5)
        .frame(width: size, height: size)
    }

    /// Nine colours after Apple Health's, a little lighter: seven of its hues, plus a yellow and a pink
    /// in the same family to fill the widest gaps around the wheel. Each identity keeps its own on every
    /// launch: FNV-1a, which (unlike Swift's `hashValue`) gives the same answer every launch.
    static let palette: [UInt32] = [
        0xAAD273, // green
        0xF6CB5A, // yellow
        0xF48D5F, // orange
        0xF3707F, // red
        0xF075B2, // pink
        0xCF70E4, // magenta
        0x8482F2, // indigo
        0x5FA7F9, // blue
        0x7BD3C8, // teal
    ]

    static func tone(for identity: String) -> RGB {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in identity.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return RGB(hex: palette[Int(hash % UInt64(palette.count))])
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

    func mixed(with other: RGB, by amount: Double) -> Color {
        Color(.sRGB, red: red + (other.red - red) * amount, green: green + (other.green - green) * amount,
              blue: blue + (other.blue - blue) * amount)
    }
}
