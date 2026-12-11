/// The weight types the tailoring builder works with: a weight
/// quadruple (the four collation levels), a key's position in the order,
/// and the code-point ordering helper. Split out of `TailoredCollator`
/// so each source file stays under 400 lines (ROADMAP M10 step 6).

/// true when `a` sorts before `b` lexicographically by code point.
func lessKeys(_ a: [UInt32], _ b: [UInt32]) -> Bool {
    let count = min(a.count, b.count)
    var i = 0
    while i < count {
        if a[i] != b[i] { return a[i] < b[i] }
        i += 1
    }
    return a.count < b.count
}

/// One weight quadruple: the four collation levels.
struct WeightQuad: Sendable {
    var primary: UInt16
    var secondary: UInt16
    var tertiary: UInt16
    var quaternary: UInt16

    init(_ primary: UInt16, _ secondary: UInt16, _ tertiary: UInt16,
         _ quaternary: UInt16 = 0) {
        self.primary = primary
        self.secondary = secondary
        self.tertiary = tertiary
        self.quaternary = quaternary
    }

    /// The highest level with a nonzero weight (1...4), or 0 for an
    /// ignorable element.
    var strength: Int {
        if quaternary != 0 { return 4 }
        if tertiary != 0 { return 3 }
        if secondary != 0 { return 2 }
        if primary != 0 { return 1 }
        return 0
    }

    /// The weight at `level` (1...4).
    func weight(atLevel level: Int) -> UInt16 {
        switch level {
        case 1: return primary
        case 2: return secondary
        case 3: return tertiary
        case 4: return quaternary
        default: return 0
        }
    }

    /// Set the weight at `level` (1...4).
    mutating func setWeight(_ value: UInt16, atLevel level: Int) {
        switch level {
        case 1: primary = value
        case 2: secondary = value
        case 3: tertiary = value
        case 4: quaternary = value
        default: break
        }
    }
}

/// A key's position in the order: its weight quadruple and the key it
/// belongs to.
struct KeyedQuad: Sendable {
    let key: [UInt32]
    let quad: WeightQuad
}