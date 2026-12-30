import CoreGraphics

/// The menu bar glyph: the app icon's flame fruit, simplified to read at 16 pt.
/// Drawn in a 100 × 100 box with y pointing down.
enum FruitShape {
    /// Stroke width for the stem, vine and swirl, in box units.
    static let line: CGFloat = 7

    /// The round body with a crown of four flame tongues, their tips hooked outward.
    static func body(in rect: CGRect) -> CGPath {
        // Left half, bottom to the stem notch, as (to, control1, control2). The right half mirrors it.
        let left: [(CGPoint, CGPoint, CGPoint)] = [
            (CGPoint(x: 11, y: 70), CGPoint(x: 29, y: 98), CGPoint(x: 11, y: 88)),
            (CGPoint(x: 14, y: 35), CGPoint(x: 11, y: 58), CGPoint(x: 19, y: 47)),
            (CGPoint(x: 30, y: 48), CGPoint(x: 20, y: 38), CGPoint(x: 27, y: 42)),
            (CGPoint(x: 33, y: 26), CGPoint(x: 30, y: 40), CGPoint(x: 36, y: 33)),
            (CGPoint(x: 46, y: 44), CGPoint(x: 39, y: 29), CGPoint(x: 44, y: 35)),
        ]
        let start = CGPoint(x: 50, y: 98)
        return path(in: rect) { p, pt in
            p.move(to: pt(start.x, start.y))
            for (to, c1, c2) in left {
                p.addCurve(to: pt(to.x, to.y), control1: pt(c1.x, c1.y), control2: pt(c2.x, c2.y))
            }
            // Walk the left half backwards, mirrored.
            let points = [start] + left.map(\.0)
            p.addLine(to: pt(100 - points[points.count - 1].x, points[points.count - 1].y))
            for index in left.indices.reversed() {
                let (_, c1, c2) = left[index]
                let to = points[index]
                p.addCurve(to: pt(100 - to.x, to.y), control1: pt(100 - c2.x, c2.y), control2: pt(100 - c1.x, c1.y))
            }
            p.closeSubpath()
        }
    }

    /// The curl inside the body, cut out of the lit glyph.
    static func swirl(in rect: CGRect) -> CGPath {
        path(in: rect) { p, pt in
            p.move(to: pt(30, 62))
            p.addCurve(to: pt(52, 86), control1: pt(28, 76), control2: pt(38, 86))
            p.addCurve(to: pt(70, 68), control1: pt(63, 86), control2: pt(70, 78))
            p.addCurve(to: pt(56, 58), control1: pt(70, 61), control2: pt(63, 57))
            p.addCurve(to: pt(52, 70), control1: pt(50, 59), control2: pt(48, 66))
        }
    }

    /// The stem and its vine: a flick up on the left, a curl on the right.
    static func stem(in rect: CGRect) -> CGPath {
        path(in: rect) { p, pt in
            p.move(to: pt(50, 44))
            p.addCurve(to: pt(49, 15), control1: pt(51, 34), control2: pt(49, 23))
            p.move(to: pt(24, 6))
            p.addCurve(to: pt(38, 15), control1: pt(24, 12), control2: pt(30, 15))
            p.addLine(to: pt(62, 15))
            p.addCurve(to: pt(78, 9), control1: pt(72, 15), control2: pt(78, 13))
            p.addCurve(to: pt(70, 5), control1: pt(78, 4), control2: pt(73, 3))
        }
    }

    private static func path(in rect: CGRect, _ build: (CGMutablePath, (CGFloat, CGFloat) -> CGPoint) -> Void) -> CGPath {
        let path = CGMutablePath()
        let scale = min(rect.width, rect.height) / 100
        let originX = rect.midX - 50 * scale
        let originY = rect.midY - 50 * scale
        build(path) { x, y in CGPoint(x: originX + x * scale, y: originY + y * scale) }
        return path
    }
}
