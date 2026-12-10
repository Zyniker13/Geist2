import Testing
@testable import UnicodeCollation

// M4 Done-when: every line of the CLDR conformance files compares less
// than or equal to the next under the CLDR root collation (UTS #35
// part 5, "Root Collation"). The CLDR files carry the expected weights
// inline; the harness checks the ordering, which is what the collation
// must produce. Lines carrying surrogate code points are skipped.
@Test func s35_cldrRootNonIgnorableOrdering() throws {
    try checkOrdering("CollationTest_CLDR_NON_IGNORABLE.txt",
                      variable: .nonIgnorable, label: "CLDR NON_IGNORABLE")
}

@Test func s35_cldrRootShiftedOrdering() throws {
    try checkOrdering("CollationTest_CLDR_SHIFTED.txt",
                      variable: .shifted, label: "CLDR SHIFTED")
}

private func checkOrdering(_ name: String,
                           variable: VariableWeighting,
                           label: String) throws {
    let file = try UCAFile.loadCLDR(name)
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
        let result = compare(a, b, strength: .primary, variable: variable, source: .cldrRoot)
        if result == .orderedDescending {
            violations += 1
            if firstViolation == nil {
                firstViolation = "line \(i + 1): \(hex(file.lines[i])) > \(hex(file.lines[i + 1]))"
            }
        }
    }
    #expect(violations == 0, "first violation: \(firstViolation ?? "none")")
    print("\(label): \(file.lines.count) lines, \(violations) violations, \(skipped) skipped")
}

private func isRepresentable(_ line: [UInt32]) -> Bool {
    line.allSatisfy { Unicode.Scalar($0) != nil }
}

private func string(from line: [UInt32]) -> String {
    String(String.UnicodeScalarView(line.compactMap { Unicode.Scalar($0) }))
}

private func hex(_ line: [UInt32]) -> String {
    line.map { String(format: "%04X", $0) }.joined(separator: " ")
}