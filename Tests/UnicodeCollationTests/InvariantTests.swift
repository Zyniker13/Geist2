import Testing
import UnicodeNormalization
@testable import UnicodeCollation

// M2 invariants (ROADMAP): on 10,000 seeded random strings mixing
// scripts, combining marks, contractions, Han, and unassigned code
// points:
// - `compare` agrees with comparing sort keys byte for byte;
// - ordering is a total order (antisymmetric and transitive on sampled
//   triples);
// - canonically equivalent strings compare equal at every strength below
//   identical.
@Test func s74_invariantsOnSeededStrings() {
    let strings = SeededStrings.make(count: 10_000)

    // compare agrees with the sort key, byte for byte.
    for a in strings.prefix(2_000) {
        for b in strings.prefix(2_000).shuffled().prefix(50) {
            let keyA = sortKey(a, strength: .tertiary)
            let keyB = sortKey(b, strength: .tertiary)
            let byKey: ComparisonResult = keyA == keyB ? .orderedSame
                : (lexLess(keyA, keyB) ? .orderedAscending : .orderedDescending)
            #expect(compare(a, b, strength: .tertiary) == byKey)
        }
    }

    // Antisymmetry and transitivity on sampled triples.
    let sample = Array(strings.prefix(300))
    for _ in 0..<2_000 {
        let a = sample.randomElement()!
        let b = sample.randomElement()!
        let c = sample.randomElement()!
        let ab = compare(a, b, strength: .tertiary)
        let ba = compare(b, a, strength: .tertiary)
        // Antisymmetric.
        #expect(opposite(ab) == ba)
        let bc = compare(b, c, strength: .tertiary)
        let ac = compare(a, c, strength: .tertiary)
        // Transitive.
        if ab == .orderedAscending && bc == .orderedAscending {
            #expect(ac == .orderedAscending)
        }
        if ab == .orderedSame && bc == .orderedSame {
            #expect(ac == .orderedSame)
        }
    }

    // Canonically equivalent strings compare equal below identical.
    for a in strings.prefix(1_000) {
        let composed = composedForm(of: a)
        for strength in [Strength.primary, .secondary, .tertiary] {
            #expect(compare(a, composed, strength: strength) == .orderedSame)
        }
    }
}

private func lexLess(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    let count = min(a.count, b.count)
    var i = 0
    while i < count {
        if a[i] != b[i] { return a[i] < b[i] }
        i += 1
    }
    return a.count < b.count
}

private func opposite(_ r: ComparisonResult) -> ComparisonResult {
    switch r {
    case .orderedAscending: return .orderedDescending
    case .orderedDescending: return .orderedAscending
    case .orderedSame: return .orderedSame
    }
}

/// A deterministic generator of strings mixing scripts, combining marks,
/// contractions, Han, and unassigned code points.
enum SeededStrings {
    static func make(count: Int) -> [String] {
        var rng = SeededRng(seed: 0x5EED)
        let pools: [[UInt32]] = [
            [0x0041, 0x0061, 0x00C5, 0x00E5, 0x00FE],       // Latin
            [0x0418, 0x0438, 0x0439, 0x0457],               // Cyrillic
            [0x4E00, 0x4E01, 0x9FFF],                       // Han
            [0x0301, 0x0306, 0x0334, 0x0591],               // combining marks
            [0x17000, 0x17001, 0x1B170],                    // Tangut, Nushu
            [0x0378, 0x08D9],                               // unassigned
        ]
        var result: [String] = []
        result.reserveCapacity(count)
        for _ in 0..<count {
            var scalars: [UInt32] = []
            let length = Int(rng.next() % 6) + 1
            for _ in 0..<length {
                let pool = pools[Int(rng.next() % UInt32(pools.count))]
                scalars.append(pool[Int(rng.next() % UInt32(pool.count))])
            }
            result.append(String(String.UnicodeScalarView(scalars.compactMap { Unicode.Scalar($0) })))
        }
        return result
    }
}

struct SeededRng {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 1 : seed }
    mutating func next() -> UInt32 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return UInt32(truncatingIfNeeded: state >> 33)
    }
}

/// The NFC form of `s`, for the canonical-equivalence invariant.
private func composedForm(of s: String) -> String {
    UnicodeNormalization.normalize(s, to: .nfc)
}