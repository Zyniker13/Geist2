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
    case quaternary   // 4: through the fourth level (tailoring-placed L4)
    case identical    // 5: everything plus the NFD code points
}

/// The result of comparing two strings (mirrors Foundation's
/// `ComparisonResult` without depending on Foundation).
public enum ComparisonResult: Sendable {
    case orderedAscending
    case orderedSame
    case orderedDescending
}

/// How variable collation elements are treated (UTS #10 section 4).
public enum VariableWeighting: Sendable {
    /// Non-ignorable: variable elements keep their weights (the default
    /// for the DUCET conformance files).
    case nonIgnorable
    /// Blanked: variable elements and any subsequent ignorable elements
    /// have all weights (except identical) zeroed.
    case blanked
    /// Shifted: variable elements are zeroed at levels one to three and
    /// a fourth-level weight is appended (old L1 for a variable
    /// element, FFFF otherwise); subsequent ignorable elements are
    /// zeroed at levels one to four.
    case shifted
}

/// Build the sort key for a string at the given strength (UTS #10
/// sections 7.3 and 7.4). Weights are big-endian 16-bit values; level
/// separators are 0x0000 inserted between levels.
///
/// The variable-weighting option (UTS #10 section 4) changes how
/// variable elements contribute: under `.shifted`, a variable element's
/// levels one to three are zeroed and a fourth-level weight is appended
/// (its old primary for a variable element, 0xFFFF otherwise), and
/// ignorable elements after a variable are zeroed at levels one to
/// four; under `.blanked`, variable and subsequent ignorable elements
/// have levels one to three zeroed.
public func sortKey(_ string: String,
                    strength: Strength = .tertiary,
                    variable: VariableWeighting = .nonIgnorable,
                    source: CollationSource = .ducet) -> [UInt8] {
    let elements = collationElements(string, source: source)
    return buildSortKey(from: elements, string: string,
                        strength: strength, variable: variable)
}

/// Build a sort key from collation elements, applying the variable-
/// weighting option (UTS #10 section 4). Each element becomes a
/// quadruple (L1, L2, L3, L4); the levels are emitted with separators.
/// `string` is the original input, used for the identical level's NFD
/// code points.
public func buildSortKey(from elements: [CollationElement],
                         string: String,
                         strength: Strength,
                         variable: VariableWeighting,
                         backwardsSecondary: Bool = false) -> [UInt8] {
    var quads: [(UInt16, UInt16, UInt16, UInt16)] = []
    quads.reserveCapacity(elements.count)
    var afterVariable = false
    for element in elements {
        let ignorable = element.primary == 0 && element.secondary == 0 && element.tertiary == 0
        switch variable {
        case .nonIgnorable:
            // A tailoring can place a weight at the fourth level
            // (UTS #35 part 5, quaternary-after `<<<<`); carry it so
            // identical-strength comparison sees it.
            quads.append((element.primary, element.secondary, element.tertiary,
                          element.quaternary))
        case .blanked:
            if element.isVariable {
                afterVariable = true
                quads.append((0, 0, 0, 0))
            } else if afterVariable && ignorable {
                quads.append((0, 0, 0, 0))
            } else {
                quads.append((element.primary, element.secondary, element.tertiary, 0))
            }
        case .shifted:
            if element.isVariable {
                afterVariable = true
                // L1..L3 zeroed; L4 = old L1 (Table 11).
                quads.append((0, 0, 0, element.primary))
            } else if afterVariable && ignorable {
                // Ignorable after a variable: zeroed at L1..L4.
                quads.append((0, 0, 0, 0))
            } else {
                // Not variable: L4 = 0xFFFF (Table 11).
                quads.append((element.primary, element.secondary, element.tertiary, 0xFFFF))
            }
        }
    }
    return emitLevels(quads, elements: elements, string: string,
                      strength: strength, variable: variable,
                      backwardsSecondary: backwardsSecondary)
}

/// Emit the level separators and weights for the quadruples, then the
/// identical level's NFD code points at identical strength.
///
/// When the elements carry U+FFFE (the merged-sort-key separator, UTS
/// #10 section 10.1.5), the levels interleave across the field
/// boundaries U+FFFE marks: for each level the fields' weights are
/// emitted in field order, so a difference in an earlier field trumps
/// any later field at that level and the fields' levels are compared
/// uniformly (UTS #10 section 1.6, Merging Sort Keys).
func emitLevels(_ quads: [(UInt16, UInt16, UInt16, UInt16)],
                elements: [CollationElement],
                string: String,
                strength: Strength,
                variable: VariableWeighting,
                backwardsSecondary: Bool = false) -> [UInt8] {
    // Split the quadruples into fields at U+FFFE. U+FFFE has the fixed
    // lowest primary weight 0200 and starts a new field; the separator
    // itself is not part of any field's weights.
    var fields: [[(UInt16, UInt16, UInt16, UInt16)]] = [[]]
    var qi = 0
    for element in elements {
        if element.scalars.contains(0xFFFE) && element.primary == 0x0200 {
            // U+FFFE: end the current field and start a new one. The
            // separator's own reserved weight opens the next field's
            // comparison so that an empty field still sorts.
            fields.append([(0x0200, 0, 0, 0)])
        } else {
            fields[fields.count - 1].append(quads[qi])
        }
        qi += 1
    }

    var key: [UInt8] = []
    let maxLevel: UInt16
    switch strength {
    case .primary: maxLevel = 1
    case .secondary: maxLevel = 2
    case .tertiary: maxLevel = 3
    case .quaternary: maxLevel = 4
    case .identical: maxLevel = 4
    }
    // Under .shifted the fourth level is part of the key up to
    // identical strength; otherwise L4 is emitted only when a tailoring
    // placed a weight there (UTS #35 part 5, quaternary-after `<<<<`),
    // so identical-strength comparison sees it.
    let hasL4 = quads.contains { $0.3 != 0 }
    let includeL4 = variable == .shifted || hasL4

    // Levels 1..3 (and L4 when included) with separators. Within a
    // level, the fields are emitted in order so the merge interleaves
    // them; a field separator (0000) ends each field's contribution.
    let levelCount = includeL4 ? 4 : 3
    for level in 1...UInt16(levelCount) {
        if level > maxLevel && !(includeL4 && level == 4 && maxLevel >= 3) { break }
        // Under a tailoring-placed L4 (not shifted), level 4 is only
        // part of the key at identical strength.
        if level == 4 && maxLevel < 4 && variable != .shifted { break }
        var emitted = false
        for (fi, field) in fields.enumerated() {
            if fi > 0 {
                // A field boundary within this level.
                key.append(0x00)
                key.append(0x00)
            }
            // Backwards secondary (UTS #10 D46): the level-2 weights are
            // scanned in reversed order within each U+FFFE-separated
            // segment, so the accents sort from the back of the string
            // to the front.
            if backwardsSecondary && level == 2 {
                for quad in field.reversed() {
                    let weight = quad.1
                    if weight != 0 {
                        key.append(UInt8(weight >> 8))
                        key.append(UInt8(weight & 0xFF))
                        emitted = true
                    }
                }
            } else {
                for quad in field {
                    let weight: UInt16
                    switch level {
                    case 1: weight = quad.0
                    case 2: weight = quad.1
                    case 3: weight = quad.2
                    default: weight = quad.3
                    }
                    if weight != 0 {
                        key.append(UInt8(weight >> 8))
                        key.append(UInt8(weight & 0xFF))
                        emitted = true
                    }
                }
            }
        }
        if emitted || level < UInt16(levelCount) {
            key.append(0x00)
            key.append(0x00)
        }
    }

    // Identical level: the NFD code points (UTS #10 7.4), interleaved
    // across the U+FFFE field boundaries like the other levels. U+FFFE
    // gets a minimal, unique weight below every code point (UTS #10
    // section 10.1.5, Reserved Weights): the reserved weight 0x00000000
    // and the code points are offset by one so U+0000 (code point 0)
    // does not collide with the 0x0000 level separator.
    if strength == .identical {
        key.append(0x00)
        key.append(0x00)
        let nfd = UnicodeNormalization.normalize(string, to: .nfd)
        let scalars = nfd.unicodeScalars.map { $0.value }
        // Split into fields at U+FFFE, matching the weight-level fields.
        var identicalFields: [[UInt32]] = [[]]
        for scalar in scalars {
            if scalar == 0xFFFE {
                identicalFields.append([])
            } else {
                identicalFields[identicalFields.count - 1].append(scalar)
            }
        }
        for (fi, field) in identicalFields.enumerated() {
            if fi > 0 {
                // The U+FFFE that opened this field emits its reserved
                // weight 0x00000000, which sorts below every code point
                // (the code points are offset by one above it).
                key.append(0x00)
                key.append(0x00)
                key.append(0x00)
                key.append(0x00)
            }
            for scalar in field {
                let v = scalar + 1 // offset above the reserved 0x00000000
                key.append(UInt8((v >> 24) & 0xFF))
                key.append(UInt8((v >> 16) & 0xFF))
                key.append(UInt8((v >> 8) & 0xFF))
                key.append(UInt8(v & 0xFF))
            }
        }
        key.append(0x00)
        key.append(0x00)
    }
    return key
}

/// Compare two strings at the given strength (UTS #10 section 7.4).
public func compare(_ a: String, _ b: String,
                    strength: Strength = .tertiary,
                    variable: VariableWeighting = .nonIgnorable,
                    source: CollationSource = .ducet) -> ComparisonResult {
    let ka = sortKey(a, strength: strength, variable: variable, source: source)
    let kb = sortKey(b, strength: strength, variable: variable, source: source)
    if ka == kb { return .orderedSame }
    return lexSortKey(ka, lessThan: kb) ? .orderedAscending : .orderedDescending
}

/// Lexicographic comparison of two sort keys: true when `a` sorts before
/// `b`. `[UInt8]` has no `<` operator, so compare byte by byte.
public func lexSortKey(_ a: [UInt8], lessThan b: [UInt8]) -> Bool {
    let count = min(a.count, b.count)
    var i = 0
    while i < count {
        if a[i] != b[i] { return a[i] < b[i] }
        i += 1
    }
    return a.count < b.count
}