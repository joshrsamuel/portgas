import Foundation

/// The colours a server's icon can take, in order around the colour wheel. Saved by name, so
/// reordering or adding colours never changes a colour a server already has.
public enum IconColor: String, CaseIterable, Codable, Sendable {
    case green, yellow, orange, red, pink, magenta, indigo, blue, teal

    public var label: String { rawValue.capitalized }

    /// A starting point for an identity's colour, the same on every launch: FNV-1a, which
    /// (unlike Swift's `hashValue`) gives the same answer every launch.
    public static func hashed(_ identity: String) -> IconColor {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in identity.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return allCases[Int(hash % UInt64(allCases.count))]
    }

    /// A colour for a new server that no server on screen already has: its hashed colour if that's
    /// free, else the free colour furthest around the wheel from every one in use, so a newcomer
    /// never lands right next to a neighbour (red beside pink). Once all are in use, the hashed one.
    public static func automatic(for identity: String, avoiding used: Set<IconColor>) -> IconColor {
        let preferred = hashed(identity)
        let free = allCases.filter { !used.contains($0) }
        guard !free.contains(preferred), !free.isEmpty else { return preferred }
        // Ties go to whichever comes first after the hashed colour, so the choice stays deterministic.
        let start = preferred.index
        return free.max { a, b in
            let (da, db) = (a.distance(toNearest: used), b.distance(toNearest: used))
            if da != db { return da < db }
            return a.steps(after: start) > b.steps(after: start)
        }!
    }

    private var index: Int { Self.allCases.firstIndex(of: self)! }

    private func steps(after start: Int) -> Int {
        (index - start + Self.allCases.count) % Self.allCases.count
    }

    /// Positions around the wheel to the closest colour in `others`.
    private func distance(toNearest others: Set<IconColor>) -> Int {
        let count = Self.allCases.count
        return others.map { other in
            let gap = abs(index - other.index)
            return min(gap, count - gap)
        }.min() ?? count
    }
}
