import Testing
@testable import UnicodeCollation

// M5: section-numbered tests for the collation settings the root
// collation implements (UTS #35 part 5, "Setting Options"; UTS #10
// section 7.4 for strength).

@Test func s74_strengthControlsWhichLevelsCompare() {
    // Strength primary compares only primary weights: "a" and "A" tie.
    #expect(compare("a", "A", strength: .primary) == .orderedSame)
    // Strength tertiary distinguishes case (a tertiary difference).
    #expect(compare("a", "A", strength: .tertiary) != .orderedSame)
    // Strength secondary still distinguishes case at the tertiary level
    // only when it reaches it; at secondary, case (tertiary) is dropped.
    #expect(compare("a", "A", strength: .secondary) == .orderedSame)
    // Primary and secondary weights still order distinct letters.
    #expect(compare("a", "b", strength: .primary) == .orderedAscending)
}

@Test func s5_backwardsSecondaryReversesLevelTwo() {
    // Backwards secondary (UTS #10 D46): the level-2 weights are scanned
    // in reversed order within each U+FFFE-separated segment. "côté"
    // carries two accents — ô (secondary 0027) before é (secondary 0024)
    // — so forward the level-2 weights read 0027 then 0024, and backwards
    // they read 0024 then 0027. A single-accent word cannot show this,
    // because reversing one weight is a no-op.
    var forward = CollationSettings.root
    forward.backwardsSecondary = false
    var backwards = CollationSettings.root
    backwards.backwardsSecondary = true
    let word = "c\u{00F4}t\u{00E9}" // côte with ô then é
    let forwardKey = sortKeyWithSettings(word, settings: forward)
    let backwardsKey = sortKeyWithSettings(word, settings: backwards)
    #expect(forwardKey != backwardsKey)
}

@Test func s5_alternateNonIgnorableKeepsVariableWeights() {
    // Non-ignorable (the root default): a space keeps its primary weight,
    // so "a b" and "ab" differ at primary strength.
    let settings = CollationSettings.root
    #expect(compareWithSettings("a b", "ab", settings: settings) != .orderedSame)
}