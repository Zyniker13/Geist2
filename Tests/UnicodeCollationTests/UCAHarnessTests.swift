import Testing

// M0 scope: the harness parses both UCA conformance files and reports
// their line counts. The less-than-or-equal comparison between adjacent
// lines arrives with the collation engine in M2; this file records the
// starting pass counts STATUS.md needs.
@Test func s9_parseNonIgnorableShort() throws {
    let file = try UCAFile.load("CollationTest_NON_IGNORABLE_SHORT.txt")
    #expect(file.lines.count == 212_066)
    print("UCAFile NON_IGNORABLE_SHORT: \(file.lines.count) lines")
}

@Test func s9_parseShiftedShort() throws {
    let file = try UCAFile.load("CollationTest_SHIFTED_SHORT.txt")
    #expect(file.lines.count == 212_066)
    print("UCAFile SHIFTED_SHORT: \(file.lines.count) lines")
}