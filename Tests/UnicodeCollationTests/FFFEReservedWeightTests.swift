import Testing
@testable import UnicodeCollation

// M5: the U+FFFE merge separator (UTS #10 section 10.1.5, Reserved
// Weights). U+FFFE maps to the fixed lowest primary weight 0200 and is
// not variable, so a sortable string built as last + U+FFFE + first
// merges its sort keys correctly: the separator compares less than any
// other character at the primary level.
@Test func s1015_fffeMergeSeparatorAtPrimary() {
    let settings = CollationSettings.root
    // The separator sorts before any other character.
    #expect(compareWithSettings("\u{FFFE}a", "a", settings: settings) == .orderedAscending)
    // A difference in the first segment trumps any further difference:
    // "cote" < "côte" at the primary level decides the merged string.
    #expect(compareWithSettings("cote\u{FFFE}x", "côte\u{FFFE}x", settings: settings) != .orderedSame)
}