import Foundation
import Testing
import UnicodeNormalization
@testable import UnicodeCollation

// M8: performance (ROADMAP). A benchmark sorts seeded strings in several
// scripts and builds their sort keys, with the root collation and with
// `de`, `ja`, and `zh-u-co-pinyin`; a scaling test checks that 4 times the
// input takes less than 8 times the time. The numbers live in
// docs/PERF.md.
//
// `scripts/check.sh` runs the quick gate: `s8_scaling` (the sub-linear
// bound) and `s8_benchmarkQuick` (a reduced 100,000-string benchmark over
// the four collations). The full 1,000,000-string benchmark is
// `s8_benchmark`, run on demand (it takes several minutes per collation).

/// Build sort keys for `count` seeded strings with `collator` and return
/// the elapsed seconds. The sort itself is by code point (a deterministic
/// order); the benchmark measures key build, not comparison correctness.
private func benchmarkSort(_ collator: (String) -> [UInt8], count: Int) -> Double {
    let strings = SeededStrings.make(count: count)
    let start = Date()
    var keys = [String: [UInt8]]()
    keys.reserveCapacity(count)
    for s in strings {
        keys[s, default: []] = collator(s)
    }
    let sorted = keys.keys.sorted { codePointLess($0, $1) }
    _ = sorted.count
    return Date().timeIntervalSince(start)
}

private func codePointLess(_ a: String, _ b: String) -> Bool {
    let ka = a.unicodeScalars.map { $0.value }
    let kb = b.unicodeScalars.map { $0.value }
    return ka.lexicographicallyPrecedes(kb)
}

/// The four collations the ROADMAP benchmark covers, as key-builder
/// closures: the root collation and the `de`, `ja`, and `zh-u-co-pinyin`
/// tailorings.
private func benchmarkCollations() -> [(String, (String) -> [UInt8])] {
    let de = LocaleCollator("de")
    let ja = LocaleCollator("ja")
    let zh = LocaleCollator("zh-u-co-pinyin")
    return [
        ("root", { sortKey($0, strength: .tertiary) }),
        ("de", { de.sortKey($0) }),
        ("ja", { ja.sortKey($0) }),
        ("zh-u-co-pinyin", { zh.sortKey($0) }),
    ]
}

// M8 quick-mode scaling test: 4 times the input takes less than 8 times
// the time (sub-linear). Uses the root collation over a small input so the
// gate stays fast.
@Test func s8_scaling() {
    let rootSortKey: (String) -> [UInt8] = { sortKey($0, strength: .tertiary) }
    let base = 25_000
    let t1 = benchmarkSort(rootSortKey, count: base)
    let t4 = benchmarkSort(rootSortKey, count: base * 4)
    print("scaling: base(\(base))=\(String(format: "%.3f", t1))s 4x(\(base * 4))=\(String(format: "%.3f", t4))s ratio=\(String(format: "%.2f", t4 / t1))")
    #expect(t4 < t1 * 8, "4x input took \(String(format: "%.2f", t4 / t1))x the time (bound is 8x)")
}

// M8 quick-mode benchmark (runs in scripts/check.sh): 100,000 seeded
// strings over the root collation and the de, ja, and zh-u-co-pinyin
// tailorings. Records the numbers for docs/PERF.md.
@Test func s8_benchmarkQuick() {
    let count = 100_000
    for (name, collator) in benchmarkCollations() {
        let seconds = benchmarkSort(collator, count: count)
        print("BENCHMARK-QUICK \(name): \(String(format: "%.2f", seconds))s for \(count) strings")
    }
}

// M8 full benchmark (run on demand, not in the quick gate): 1,000,000
// seeded strings over the root collation and the de, ja, and
// zh-u-co-pinyin tailorings. Disabled so `scripts/check.sh` (and CI) do
// not run the ~10-minute full benchmark; run it on demand with
// `swift test --filter s8_benchmark` after removing `.disabled`.
@Test(.disabled("on-demand full benchmark; see docs/PERF.md"))
func s8_benchmark() async throws {
    let count = 1_000_000
    for (name, collator) in benchmarkCollations() {
        let seconds = benchmarkSort(collator, count: count)
        print("BENCHMARK \(name): \(String(format: "%.2f", seconds))s for \(count) strings")
    }
}