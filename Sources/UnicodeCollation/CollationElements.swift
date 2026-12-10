/// M1: turning NFD text into collation elements (UTS #10 sections 7.2
/// and 7.3) against the DUCET.
///
/// The DUCET table is not sorted by code point (allkeys.txt groups
/// variable-weight entries separately), so lookups go through a
/// dictionary built once at first use.

import UnicodeNormalization

/// One collation element: a weight triple and the NFD code points it
/// covers (one or more for a contraction).
public struct CollationElement: Sendable {
    public let primary: UInt16
    public let secondary: UInt16
    public let tertiary: UInt16
    public let scalars: [UInt32]
}

/// The DUCET lookup, built once.
public enum DUCETLookup: Sendable {
    /// Single-code-point entries by code point.
    static let singles: [UInt32: DUCETEntry] = {
        var map: [UInt32: DUCETEntry] = [:]
        map.reserveCapacity(40_000)
        switch parsedDUCET {
        case .parsed(let entries, _):
            for entry in entries where entry.scalars.count == 1 {
                map[entry.scalars[0]] = entry
            }
        case .unparse:
            break
        }
        return map
    }()

    /// Contraction entries (length >= 2) grouped by their first code
    /// point, longest first for the longest-match rule (UTS #10 7.2).
    static let contractions: [UInt32: [[UInt32]: DUCETEntry]] = {
        var map: [UInt32: [[UInt32]: DUCETEntry]] = [:]
        switch parsedDUCET {
        case .parsed(let entries, _):
            for entry in entries where entry.scalars.count >= 2 {
                map[entry.scalars[0], default: [:]][entry.scalars] = entry
            }
        case .unparse:
            break
        }
        return map
    }()

    /// The entry for a single code point, or nil.
    static func entry(for scalar: UInt32) -> DUCETEntry? {
        singles[scalar]
    }

    /// The longest contraction entry whose key is a prefix of `scalars`
    /// starting at `start`, or nil. `scalars` is the NFD sequence.
    static func longestContraction(_ scalars: [UInt32], from start: Int) -> (DUCETEntry, Int)? {
        guard let byKey = contractions[scalars[start]] else { return nil }
        var best: (DUCETEntry, Int)?
        // Try the longest keys first: the DUCET's contractions run up to
        // 3 code points (checked at generation time).
        for length in stride(from: 3, through: 2, by: -1) {
            guard start + length <= scalars.count else { continue }
            let key = Array(scalars[start..<(start + length)])
            if let entry = byKey[key] {
                if best == nil || length > best!.1 - start {
                    best = (entry, start + length)
                }
            }
        }
        return best
    }

    /// Implicit weights (UTS #10 section 10.1): the weight for a code
    /// point in one of the @implicitweights ranges, or nil.
    static func implicitWeight(for scalar: UInt32) -> UInt16? {
        switch parsedDUCET {
        case .parsed(_, let ranges):
            for range in ranges where range.start <= scalar && scalar <= range.end {
                return range.weight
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
public func collationElements(_ string: String) -> [CollationElement] {
    let nfd = UnicodeNormalization.normalize(string, to: .nfd)
    let scalars = nfd.unicodeScalars.map { UInt32($0.value) }
    var elements: [CollationElement] = []
    var i = 0
    while i < scalars.count {
        if let (entry, next) = DUCETLookup.longestContraction(scalars, from: i) {
            for weight in entry.weights {
                elements.append(CollationElement(primary: weight.primary,
                                                 secondary: weight.secondary,
                                                 tertiary: weight.tertiary,
                                                 scalars: Array(scalars[i..<next])))
            }
            i = next
            continue
        }
        if let entry = DUCETLookup.entry(for: scalars[i]) {
            for weight in entry.weights {
                elements.append(CollationElement(primary: weight.primary,
                                                 secondary: weight.secondary,
                                                 tertiary: weight.tertiary,
                                                 scalars: [scalars[i]]))
            }
            i += 1
            continue
        }
        if let weight = DUCETLookup.implicitWeight(for: scalars[i]) {
            elements.append(CollationElement(primary: weight, secondary: 0,
                                             tertiary: 0, scalars: [scalars[i]]))
            i += 1
            continue
        }
        // No mapping and no implicit weight: the code point takes an
        // implicit weight of its own code point value (UTS #10 10.1,
        // the rule for unassigned code points outside the listed
        // ranges), at the primary level only.
        elements.append(CollationElement(primary: UInt16(truncatingIfNeeded: scalars[i]),
                                         secondary: 0, tertiary: 0,
                                         scalars: [scalars[i]]))
        i += 1
    }
    return elements
}