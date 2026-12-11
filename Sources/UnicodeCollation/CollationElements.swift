/// M1: turning NFD text into collation elements (UTS #10 sections 7.2
/// and 7.3) against the DUCET.
///
/// The DUCET table is not sorted by code point (allkeys.txt groups
/// variable-weight entries separately), so lookups go through a
/// dictionary built once at first use.

import UnicodeNormalization

/// One collation element: a weight quadruple and the NFD code points it
/// covers (one or more for a contraction).
public struct CollationElement: Sendable {
    public var primary: UInt16
    public var secondary: UInt16
    public var tertiary: UInt16
    /// The fourth-level weight (UTS #35 part 5, quaternary-after `<<<<`).
    /// Zero unless a tailoring places a weight at the fourth level.
    public var quaternary: UInt16
    /// true when the element's primary weight is variable (the DUCET's
    /// `[*` marker), for the variable-weighting options (UTS #10
    /// section 4).
    public let isVariable: Bool
    public let scalars: [UInt32]

    public init(primary: UInt16, secondary: UInt16, tertiary: UInt16,
                quaternary: UInt16 = 0, isVariable: Bool, scalars: [UInt32]) {
        self.primary = primary
        self.secondary = secondary
        self.tertiary = tertiary
        self.quaternary = quaternary
        self.isVariable = isVariable
        self.scalars = scalars
    }
}

/// The DUCET lookup, built once.
public enum DUCETLookup: Sendable {
    /// Single-code-point entries by code point, for a source.
    static func singles(_ source: CollationSource) -> [UInt32: DUCETEntry] {
        var map: [UInt32: DUCETEntry] = [:]
        map.reserveCapacity(40_000)
        switch table(source) {
        case .parsed(let entries, _):
            for entry in entries where entry.scalars.count == 1 {
                map[entry.scalars[0]] = entry
            }
        case .unparse:
            break
        }
        return map
    }

    /// Contraction entries (length >= 2) grouped by their first code
    /// point, longest first for the longest-match rule (UTS #10 7.2).
    static func contractions(_ source: CollationSource) -> [UInt32: [[UInt32]: DUCETEntry]] {
        var map: [UInt32: [[UInt32]: DUCETEntry]] = [:]
        switch table(source) {
        case .parsed(let entries, _):
            for entry in entries where entry.scalars.count >= 2 {
                map[entry.scalars[0], default: [:]][entry.scalars] = entry
            }
        case .unparse:
            break
        }
        return map
    }

    /// The parsed table for a source.
    static func table(_ source: CollationSource) -> ParsedDUCET {
        source == .cldrRoot ? parsedCLDR : parsedDUCET
    }

    /// The default (DUCET) indexes, built once.
    static let singles = singles(.ducet)
    static let contractions = contractions(.ducet)

    /// The CLDR root indexes, built once.
    static let cldrSingles = singles(.cldrRoot)
    static let cldrContractions = contractions(.cldrRoot)

    /// The entry for a single code point, or nil, for a source.
    static func entry(for scalar: UInt32, source: CollationSource = .ducet) -> DUCETEntry? {
        (source == .ducet ? singles : cldrSingles)[scalar]
    }

    /// The longest contraction entry whose key matches a prefix of
    /// `scalars` starting at `start`, or nil. `scalars` is the NFD
    /// sequence.
    ///
    /// This implements UTS #10 section 7.2, steps S2.1 through S2.1.3:
    /// find the longest contiguous match, then extend it
    /// discontiguously by skipping unblocked non-starters. A non-
    /// starter C2 is unblocked with respect to a preceding C1 when no
    /// intervening character B has ccc(B) = 0 or ccc(B) >= ccc(C2)
    /// (D34, D35); the search skips over unblocked non-starters
    /// looking for the next key member.
    static func longestContraction(_ scalars: [UInt32], from start: Int,
                                   source: CollationSource = .ducet) -> (DUCETEntry, Int)? {
        let contractions = source == .ducet ? contractions : cldrContractions
        guard let byKey = contractions[scalars[start]] else { return nil }
        var best: (DUCETEntry, Int)?
        // Try the longest keys first: the DUCET's contractions run up to
        // 3 code points (checked at generation time).
        for length in stride(from: 3, through: 2, by: -1) {
            // Contiguous match.
            if start + length <= scalars.count {
                let key = Array(scalars[start..<(start + length)])
                if let entry = byKey[key] {
                    if best == nil || length > best!.1 - start {
                        best = (entry, start + length)
                    }
                }
            }
            // Discontiguous match: the key's members appear in order,
            // skipping unblocked non-starters between them.
            if let (entry, end) = discontiguousMatch(byKey, scalars: scalars,
                                                     start: start, length: length) {
                if best == nil || (end - start) > (best!.1 - start) {
                    best = (entry, end)
                }
            }
        }
        return best
    }

    /// Match a contraction key of `length` members against `scalars`
    /// starting at `start`, skipping unblocked non-starters between
    /// members (UTS #10 section 7.2, S2.1.1 to S2.1.3). Returns the
    /// entry and the index just past the last consumed code point, or
    /// nil.
    private static func discontiguousMatch(_ byKey: [[UInt32]: DUCETEntry],
                                           scalars: [UInt32],
                                           start: Int,
                                           length: Int) -> (DUCETEntry, Int)? {
        for (key, entry) in byKey where key.count == length {
            var i = start + 1 // key[0] already matched at scalars[start]
            var member = 1
            while member < key.count && i < scalars.count {
                if scalars[i] == key[member] {
                    member += 1
                    i += 1
                } else {
                    let c2 = key[member]
                    let cccC2 = canonicalCombiningClass(c2)
                    // D34: the intervening character blocks the match
                    // when ccc(B) = 0 or ccc(B) >= ccc(C2). Only an
                    // unblocked non-starter (ccc(B) > 0 and
                    // ccc(B) < ccc(C2)) may be skipped.
                    let cccB = canonicalCombiningClass(scalars[i])
                    guard cccB > 0 && cccB < cccC2 else { break }
                    i += 1
                }
            }
            if member == key.count {
                return (entry, i)
            }
        }
        return nil
    }

    /// Implicit weights (UTS #10 section 10.1): the weight for a code
    /// point in one of the @implicitweights ranges, or nil.
    static func implicitWeight(for scalar: UInt32) -> UInt16? {
        implicitRange(for: scalar)?.weight
    }

    /// The @implicitweights range containing `scalar`, or nil (UTS #10
    /// section 10.1.3).
    static func implicitRange(for scalar: UInt32) -> DUCETRange? {
        switch parsedDUCET {
        case .parsed(_, let ranges):
            for range in ranges where range.start <= scalar && scalar <= range.end {
                return range
            }
        case .unparse:
            break
        }
        return nil
    }
}

/// Turn a string into collation elements under the DUCET (UTS #10
/// section 7.2). The input is normalized to NFD first (section 7.1).
/// A key with several weight groups contributes one collation element
/// per group, in order.
public func collationElements(_ string: String,
                              source: CollationSource = .ducet) -> [CollationElement] {
    // Fast path: when the string is already NFD (the common case for
    // Latin-1 text and precomposed input), skip the full normalization.
    // `isNormalized` has a sound quick-check fast path, so this is a
    // cheap guard, not a second normalization.
    let nfd: String
    if UnicodeNormalization.isNormalized(string, to: .nfd) {
        nfd = string
    } else {
        nfd = UnicodeNormalization.normalize(string, to: .nfd)
    }
    let scalars = nfd.unicodeScalars.map { UInt32($0.value) }
    var elements: [CollationElement] = []
    var i = 0
    while i < scalars.count {
        if let (entry, next) = DUCETLookup.longestContraction(scalars, from: i, source: source) {
            for weight in entry.weights {
                elements.append(CollationElement(primary: weight.primary,
                                                 secondary: weight.secondary,
                                                 tertiary: weight.tertiary,
                                                 isVariable: weight.isVariable,
                                                 scalars: Array(scalars[i..<next])))
            }
            i = next
            continue
        }
        if let entry = DUCETLookup.entry(for: scalars[i], source: source) {
            for weight in entry.weights {
                elements.append(CollationElement(primary: weight.primary,
                                                 secondary: weight.secondary,
                                                 tertiary: weight.tertiary,
                                                 isVariable: weight.isVariable,
                                                 scalars: [scalars[i]]))
            }
            i += 1
            continue
        }
        if let range = DUCETLookup.implicitRange(for: scalars[i]) {
            // UTS #10 section 10.1.3: an implicit-weight code point maps
            // to a pair of collation elements
            // [.AAAA.0020.0002][.BBBB.0000.0000]. The kind selects the
            // formula: family ranges use the line's AAAA and
            // BBBB = (CP - base) | 0x8000; Han core uses
            // AAAA = 0xFB40 + (CP >> 15); Han other uses
            // AAAA = 0xFB80 + (CP >> 15); both Han forms use
            // BBBB = (CP & 0x7FFF) | 0x8000.
            let aaaa: UInt16
            let bbbb: UInt16
            switch range.kind {
            case 1:
                aaaa = 0xFB40 + UInt16(scalars[i] >> 15)
                bbbb = UInt16((scalars[i] & 0x7FFF) | 0x8000)
            case 2:
                aaaa = 0xFB80 + UInt16(scalars[i] >> 15)
                bbbb = UInt16((scalars[i] & 0x7FFF) | 0x8000)
            default:
                aaaa = range.weight
                bbbb = UInt16((scalars[i] - range.base) | 0x8000)
            }
            elements.append(CollationElement(primary: aaaa, secondary: 0x0020,
                                             tertiary: 0x0002, isVariable: false,
                                             scalars: [scalars[i]]))
            elements.append(CollationElement(primary: bbbb, secondary: 0,
                                             tertiary: 0, isVariable: false,
                                             scalars: [scalars[i]]))
            i += 1
            continue
        }
        // No mapping and no implicit weight: an unassigned or other code
        // point (UTS #10 section 10.1.2, Table 16 "Unassigned" row) maps
        // to the pair [.AAAA.0020.0002][.BBBB.0000.0000] with
        // AAAA = 0xFBC0 + (CP >> 15) and BBBB = (CP & 0x7FFF) | 0x8000.
        let aaaa = 0xFBC0 + UInt16(scalars[i] >> 15)
        let bbbb = UInt16((scalars[i] & 0x7FFF) | 0x8000)
        elements.append(CollationElement(primary: aaaa, secondary: 0x0020,
                                         tertiary: 0x0002, isVariable: false,
                                         scalars: [scalars[i]]))
        elements.append(CollationElement(primary: bbbb, secondary: 0,
                                         tertiary: 0, isVariable: false,
                                         scalars: [scalars[i]]))
        i += 1
    }
    return elements
}