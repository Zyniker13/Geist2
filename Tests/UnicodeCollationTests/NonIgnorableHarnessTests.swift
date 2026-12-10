import Testing
@testable import UnicodeCollation

// M2 Done-when: every line of CollationTest_NON_IGNORABLE_SHORT.txt
// compares less than or equal to the next under the DUCET (UTS #10
// section 9). The file's ordering is at primary strength: combining
// marks that differ only above the primary level tie, and the file's
// header rule for ties allows equal adjacent lines.
//
// Lines carrying surrogate code points (U+D800..U+DFFF) are skipped:
// those are not valid Unicode scalar values, so a Swift `String` cannot
// hold them and the library's String-based API never sees them.
@Test func s9_nonIgnorableShortOrdering() throws {
    let file = try UCAFile.load("CollationTest_NON_IGNORABLE_SHORT.txt")
    var violations = 0
    var skipped = 0
    var firstViolation: String?
    for i in 0..<(file.lines.count - 1) {
        guard isRepresentable(file.lines[i]), isRepresentable(file.lines[i + 1]) else {
            skipped += 1
            continue
        }
        let a = string(from: file.lines[i])
        let b = string(from: file.lines[i + 1])
        let result = compare(a, b, strength: .primary)
        if result == .orderedDescending {
            violations += 1
            if firstViolation == nil {
                firstViolation = "line \(i + 1): \(hex(file.lines[i])) > \(hex(file.lines[i + 1]))"
            }
        }
    }
    #expect(violations == 0, "first violation: \(firstViolation ?? "none")")
    print("NON_IGNORABLE_SHORT: \(file.lines.count) lines, \(violations) violations, \(skipped) skipped (surrogates)")
}

/// true when every code point in `line` is a valid Unicode scalar (not a
/// surrogate), so a Swift `String` can hold it.
private func isRepresentable(_ line: [UInt32]) -> Bool {
    line.allSatisfy { Unicode.Scalar($0) != nil }
}

private func string(from line: [UInt32]) -> String {
    String(String.UnicodeScalarView(line.compactMap { Unicode.Scalar($0) }))
}

private func hex(_ line: [UInt32]) -> String {
    line.map { String(format: "%04X", $0) }.joined(separator: " ")
}