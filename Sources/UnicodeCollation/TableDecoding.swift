/// Runtime decoding of the generated collation tables (M0+).
///
/// The generator writes the tables as string literals; decoding happens
/// at first use so the compiler never holds large typed literals.

/// One collation element from the DUCET: the key sequence it matches and
/// its weights. A single code point has `end == codePoint` and
/// `length == 1`; a contraction key spans `length` code points.
public struct DUCETEntry: Sendable {
    public let codePoint: UInt32
    public let endCodePoint: UInt32
    public let length: UInt8
    /// true when the primary weight is variable (the `[*` marker).
    public let isVariable: Bool
    /// true when the element is a non-starter (the `!` marker).
    public let isNonStarter: Bool
    public let primary: UInt16
    public let secondary: UInt16
    public let tertiary: UInt16
}

/// An implicit-weight range (UTS #10 section 10.1).
public struct DUCETRange: Sendable {
    public let start: UInt32
    public let end: UInt32
    public let weight: UInt16
}

/// The parsed DUCET, built once at first use.
public enum ParsedDUCET: Sendable {
    case unparse
    case parsed(entries: [DUCETEntry], ranges: [DUCETRange])
}

extension ParsedDUCET {
    static let parsed: ParsedDUCET = {
        let entries: [DUCETEntry] = decodeEntries(DUCETData.weightsHex)
        let ranges: [DUCETRange] = decodeRanges(DUCETData.rangesHex)
        return .parsed(entries: entries, ranges: ranges)
    }()
}

func decodeEntries(_ hex: String) -> [DUCETEntry] {
    // Each entry is 27 hex digits: 6 start + 6 end code points, 2 length,
    // 1 flag, 4+4+4 weights.
    var result: [DUCETEntry] = []
    result.reserveCapacity(hex.count / 27)
    var index = hex.startIndex
    while index < hex.endIndex {
        let chunk = hex[index...]
        guard chunk.count >= 27 else { break }
        let end = chunk.index(chunk.startIndex, offsetBy: 27)
        let s = chunk[chunk.startIndex..<end]
        let cp = UInt32(s.prefix(6), radix: 16)!
        let endCP = UInt32(s.dropFirst(6).prefix(6), radix: 16)!
        let length = UInt8(s.dropFirst(12).prefix(2), radix: 16)!
        let flag = UInt8(s.dropFirst(14).prefix(1), radix: 16)!
        let p = UInt16(s.dropFirst(15).prefix(4), radix: 16)!
        let sec = UInt16(s.dropFirst(19).prefix(4), radix: 16)!
        let ter = UInt16(s.dropFirst(23).prefix(4), radix: 16)!
        result.append(DUCETEntry(codePoint: cp,
                                 endCodePoint: endCP,
                                 length: length,
                                 isVariable: flag == 1,
                                 isNonStarter: flag == 2,
                                 primary: p, secondary: sec, tertiary: ter))
        index = end
    }
    return result
}

func decodeRanges(_ hex: String) -> [DUCETRange] {
    var result: [DUCETRange] = []
    result.reserveCapacity(hex.count / 16)
    var index = hex.startIndex
    while index < hex.endIndex {
        let chunk = hex[index...]
        guard chunk.count >= 16 else { break }
        let end = chunk.index(chunk.startIndex, offsetBy: 16)
        let s = chunk[chunk.startIndex..<end]
        let start = UInt32(s.prefix(6), radix: 16)!
        let stop = UInt32(s.dropFirst(6).prefix(6), radix: 16)!
        let w = UInt16(s.dropFirst(12).prefix(4), radix: 16)!
        result.append(DUCETRange(start: start, end: stop, weight: w))
        index = end
    }
    return result
}