/// Runtime decoding of the generated collation tables (M0+).
///
/// The generator writes the tables as string literals; decoding happens
/// at first use so the compiler never holds large typed literals.

/// One weight group of a collation element.
public struct DUCETWeight: Sendable {
    /// true when the primary weight is variable (the `[*` marker).
    public let isVariable: Bool
    /// true when the group is a non-starter (the `!` marker).
    public let isNonStarter: Bool
    public let primary: UInt16
    public let secondary: UInt16
    public let tertiary: UInt16
}

/// One collation element from the DUCET: the key sequence it matches and
/// its weight groups. A single code point has `scalars.count == 1`; a
/// contraction key has more. Most lines carry one group; some carry up
/// to four.
public struct DUCETEntry: Sendable {
    public let scalars: [UInt32]
    public let weights: [DUCETWeight]
}

/// An implicit-weight range (UTS #10 section 10.1.3).
public struct DUCETRange: Sendable {
    public let start: UInt32
    public let end: UInt32
    /// AAAA: the range's base primary weight (kind 0 only).
    public let weight: UInt16
    /// The script family's base code point (kind 0 only): BBBB =
    /// (CP - base) | 0x8000.
    public let base: UInt32
    /// How to compute the pair: 0 = family (AAAA is `weight`, BBBB =
    /// (CP - base) | 0x8000); 1 = Han core (AAAA = 0xFB40 + (CP >> 15),
    /// BBBB = (CP & 0x7FFF) | 0x8000); 2 = Han other (AAAA = 0xFB80 +
    /// (CP >> 15), same BBBB).
    public let kind: UInt8
}

/// The parsed DUCET, built once at first use. `parsedDUCET` memoizes;
/// the case name `parsed` is taken by the enum.
public enum ParsedDUCET: Sendable {
    case unparse
    case parsed(entries: [DUCETEntry], ranges: [DUCETRange])
}

let parsedDUCET: ParsedDUCET = {
    let entries: [DUCETEntry] = decodeEntries(DUCETData.weightsHex)
    let ranges: [DUCETRange] = decodeRanges(DUCETData.rangesHex)
    return .parsed(entries: entries, ranges: ranges)
}()

/// The parsed CLDR root collation (allkeys_CLDR.txt), built once at
/// first use. Its implicit-weight ranges and non-starters are the same
/// as the DUCET's; only the weight entries differ.
let parsedCLDR: ParsedDUCET = {
    let entries: [DUCETEntry] = decodeEntries(DUCETData.cldrWeightsHex)
    let ranges: [DUCETRange] = decodeRanges(DUCETData.rangesHex)
    return .parsed(entries: entries, ranges: ranges)
}()

/// Which collation table the engine reads (UTS #35 part 5, "Root
/// Collation").
public enum CollationSource: Sendable, Equatable {
    /// The Default Unicode Collation Element Table (allkeys.txt).
    case ducet
    /// The CLDR root collation (allkeys_CLDR.txt).
    case cldrRoot
}

/// Canonical combining class of a code point, from the packed
/// non-starter table (UTS #10 section 7.2, D33). Code points not in the
/// table have ccc 0.
let combiningClasses: [UInt32: UInt8] = {
    var map: [UInt32: UInt8] = [:]
    map.reserveCapacity(DUCETData.nonStartersHex.count / 8)
    var index = DUCETData.nonStartersHex.startIndex
    while index < DUCETData.nonStartersHex.endIndex {
        let end = DUCETData.nonStartersHex.index(index, offsetBy: 8)
        let cp = UInt32(DUCETData.nonStartersHex[index..<DUCETData.nonStartersHex.index(index, offsetBy: 6)], radix: 16)!
        let ccc = UInt8(DUCETData.nonStartersHex[DUCETData.nonStartersHex.index(index, offsetBy: 6)..<end], radix: 16)!
        map[cp] = ccc
        index = end
    }
    return map
}()

/// The canonical combining class of `scalar` (0 when not a combining
/// mark).
func canonicalCombiningClass(_ scalar: UInt32) -> UInt8 {
    combiningClasses[scalar] ?? 0
}

func decodeEntries(_ hex: String) -> [DUCETEntry] {
    // Each entry: 2 length hex, 1 group-count hex, then length code
    // points (6 hex each), then per group: 1 flag hex + 4+4+4 weight hex.
    var result: [DUCETEntry] = []
    var index = hex.startIndex
    while index < hex.endIndex {
        let chunk = hex[index...]
        guard chunk.count >= 3 else { break }
        let lengthStart = chunk.startIndex
        let length = Int(UInt8(String(chunk[lengthStart..<chunk.index(lengthStart, offsetBy: 2)]), radix: 16)!)
        let countStart = chunk.index(lengthStart, offsetBy: 2)
        let groupCount = Int(UInt8(String(chunk[countStart..<chunk.index(countStart, offsetBy: 2)]), radix: 16)!)
        var after = chunk.index(countStart, offsetBy: 2)
        var scalars: [UInt32] = []
        scalars.reserveCapacity(length)
        for _ in 0..<length {
            let end = chunk.index(after, offsetBy: 6)
            scalars.append(UInt32(chunk[after..<end], radix: 16)!)
            after = end
        }
        var weights: [DUCETWeight] = []
        weights.reserveCapacity(groupCount)
        for _ in 0..<groupCount {
            guard after < chunk.endIndex else { break }
            let flagStart = after
            let flag = UInt8(String(chunk[flagStart..<chunk.index(flagStart, offsetBy: 2)]), radix: 16)!
            let wEnd = chunk.index(after, offsetBy: 14)
            let pStart = chunk.index(after, offsetBy: 2)
            let w4 = chunk.index(pStart, offsetBy: 4)
            let w8 = chunk.index(w4, offsetBy: 4)
            weights.append(DUCETWeight(isVariable: flag == 1,
                                       isNonStarter: flag == 2,
                                       primary: UInt16(chunk[pStart..<w4], radix: 16)!,
                                       secondary: UInt16(chunk[w4..<w8], radix: 16)!,
                                       tertiary: UInt16(chunk[w8..<wEnd], radix: 16)!))
            after = wEnd
        }
        result.append(DUCETEntry(scalars: scalars, weights: weights))
        index = after
    }
    return result
}

func decodeRanges(_ hex: String) -> [DUCETRange] {
    // Each range: 6+6 hex digits start, end + 4 hex digits weight +
    // 6 hex digits base + 2 hex digits kind.
    var result: [DUCETRange] = []
    result.reserveCapacity(hex.count / 24)
    var index = hex.startIndex
    while index < hex.endIndex {
        let chunk = hex[index...]
        guard chunk.count >= 24 else { break }
        let end = chunk.index(chunk.startIndex, offsetBy: 24)
        let s = chunk[chunk.startIndex..<end]
        let start = UInt32(s.prefix(6), radix: 16)!
        let stop = UInt32(s.dropFirst(6).prefix(6), radix: 16)!
        let w = UInt16(s.dropFirst(12).prefix(4), radix: 16)!
        let base = UInt32(s.dropFirst(16).prefix(6), radix: 16)!
        let kind = UInt8(s.dropFirst(22).prefix(2), radix: 16)!
        result.append(DUCETRange(start: start, end: stop, weight: w, base: base, kind: kind))
        index = end
    }
    return result
}