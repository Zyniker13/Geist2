import Testing
@testable import UnicodeCollation

// M9: the README API guide's examples, verified against the real API
// (ROADMAP M9: "examples verified against the real API by a test"). Each
// test mirrors one README code block so a broken example fails here.
@Test func s9_readmeSortKeyAndCompare() {
    let key = sortKey("café", strength: .tertiary)
    #expect(!key.isEmpty)
    #expect(compare("cote", "côte", strength: .secondary) == .orderedAscending)
    #expect(compare("a", "B", strength: .primary) == .orderedAscending)
}

@Test func s9_readmeSettings() {
    let settings = CollationSettings(strength: .primary,
                                     numericOrdering: true)
    let collator = Collator(settings: settings)
    // numeric: 2 < 10.
    #expect(collator.compare("item2", "item10") == .orderedAscending)
}

@Test func s9_readmeLocaleTailorings() {
    let german = LocaleCollator("de")
    #expect(german.compare("o", "ö", strength: .primary) == .orderedSame)
    let pinyin = LocaleCollator("zh-u-co-pinyin")
    #expect(!pinyin.sortKey("中").isEmpty)
}

@Test func s9_readmeTailoringRules() throws {
    let rules = try parseTailoringRules("&a=â &b<bz")
    let tailored = TailoredCollator(rules: rules)
    #expect(tailored.compare("a", "â", strength: .primary) == .orderedSame)
}