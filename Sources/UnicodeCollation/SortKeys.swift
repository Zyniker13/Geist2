/// M2: sort keys and comparison (UTS #10 sections 7.3 and 7.4).
///
/// A sort key is the sequence of collation elements' weights with level
/// separators: at strength n, weights at levels above n are dropped and
/// a separator marks the end of each retained level. The identical
/// level (strength 4 / identical) appends the NFD code points as a
/// final key.

import UnicodeNormalization

/// The collation strength (UTS #10 section 4, "Collation Strengths").
public enum Strength: Sendable {
    case primary      // 1: only primary weights
    case secondary    // 2: primary and secondary
    case tertiary     // 3: primary, secondary, tertiary (default)
    case identical    // 4: everything plus the NFD code points
}

/// The result of comparing two strings (mirrors Foundation's
/// `ComparisonResult` without depending on Foundation).
public enum ComparisonResult: Sendable {
    case orderedAscending
    case orderedSame
    case orderedDescending
}

/// Build the sort key for a string at the given strength (UTS #10
/// sections 7.3 and 7.4). Weights are big-endian 16-bit values; level
/// separators are 0x0000 inserted between levels.
public func sortKey(_ string: String, strength: Strength = .tertiary) -> [UInt8] {
    let elements = collationElements(string)
    var key: [UInt8] = []
    let maxLevel: UInt16
    switch strength {
    case .primary: maxLevel = 1
    case .secondary: maxLevel = 2
    case .tertiary: maxLevel = 3
    case .identical: maxLevel = 4
    }

    // Levels 1..3 from the weight triples, with separators.
    for level in 1...3 {
        if UInt16(level) > maxLevel { break }
        var emitted = false
        for element in elements {
            let weight: UInt16
            switch level {
            case 1: weight = element.primary
            case 2: weight = element.secondary
            default: weight = element.tertiary
            }
            if weight != 0 {
                key.append(UInt8(weight >> 8))
                key.append(UInt8(weight & 0xFF))
                emitted = true
            }
        }
        // A separator ends every level that had any weight, and also
        // separates the levels from each other (UTS #10 7.3).
        if emitted || level < 3 {
            key.append(0x00)
            key.append(0x00)
        }
    }

    // Identical level: the NFD code points (UTS #10 7.4).
    if strength == .identical {
        key.append(0x00)
        key.append(0x00)
        let nfd = UnicodeNormalization.normalize(string, to: .nfd)
        for scalar in nfd.unicodeScalars {
            let v = scalar.value
            key.append(UInt8((v >> 24) & 0xFF))
            key.append(UInt8((v >> 16) & 0xFF))
            key.append(UInt8((v >> 8) & 0xFF))
            key.append(UInt8(v & 0xFF))
        }
        key.append(0x00)
        key.append(0x00)
    }
    return key
}

/// Compare two strings at the given strength (UTS #10 section 7.4).
public func compare(_ a: String, _ b: String, strength: Strength = .tertiary) -> ComparisonResult {
    let ka = sortKey(a, strength: strength)
    let kb = sortKey(b, strength: strength)
    if ka == kb { return .orderedSame }
    return lexSortKey(ka, lessThan: kb) ? .orderedAscending : .orderedDescending
}

/// Lexicographic comparison of two sort keys: true when `a` sorts before
/// `b`. `[UInt8]` has no `<` operator, so compare byte by byte.
private func lexSortKey(_ a: [UInt8], lessThan b: [UInt8]) -> Bool {
    let count = min(a.count, b.count)
    var i = 0
    while i < count {
        if a[i] != b[i] { return a[i] < b[i] }
        i += 1
    }
    return a.count < b.count
}