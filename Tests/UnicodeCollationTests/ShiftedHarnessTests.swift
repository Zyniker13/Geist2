import Testing
@testable import UnicodeCollation

// M3 Done-when: every line of CollationTest_SHIFTED_SHORT.txt compares
// less than or equal to the next under the DUCET with the Shifted
// variable-weighting option (UTS #10 section 4, section 9). Lines
// carrying surrogate code points are skipped: they are not valid
// Unicode scalars, so a Swift `String` cannot hold them.
@Test func s4_shiftedShortOrdering() throws {
    let file = try UCAFile.load("CollationTest_SHIFTED_SHORT.txt")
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
        let result = compare(a, b, strength: .primary, variable: .shifted)
        if result == .orderedDescending {
            violations += 1
            if firstViolation == nil {
                firstViolation = "line \(i + 1): \(hex(file.lines[i])) > \(hex(file.lines[i + 1]))"
            }
        }
    }
    #expect(violations == 0, "first violation: \(firstViolation ?? "none")")
    print("SHIFTED_SHORT: \(file.lines.count) lines, \(violations) violations, \(skipped) skipped (surrogates)")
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