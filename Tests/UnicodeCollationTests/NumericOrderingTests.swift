import Testing
@testable import UnicodeCollation

// M5: numeric ordering (UTS #35 part 5, "Numeric Ordering", the `kn`
// setting). A run of decimal digits compares by its numeric value at
// the primary level, so "11" < "101" and "01" == "1".
@Test func s5_numericOrderingComparesByValue() {
    var settings = CollationSettings.root
    settings.numericOrdering = true
    #expect(compareWithSettings("11b", "101a", settings: settings) == .orderedAscending)
    #expect(compareWithSettings("01", "1", settings: settings) == .orderedSame)
    #expect(compareWithSettings("a2", "a12", settings: settings) == .orderedAscending)
}

@Test func s5_numericOrderingOffComparesByWeight() {
    // Without numeric ordering the digits collate by their DUCET weights,
    // so "a12" does not compare by numeric value.
    let settings = CollationSettings.root
    #expect(compareWithSettings("01", "1", settings: settings) != .orderedSame)
}