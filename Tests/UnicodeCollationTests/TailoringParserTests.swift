import Testing
@testable import UnicodeCollation

// M6: the LDML collation tailoring rule parser (UTS #35 part 5,
// "Collation Tailorings"). Section-numbered tests cover each operator
// and option the syntax provides.

@Test func s35_resetAndRelationOperator() throws {
    // A reset followed by a primary-after relation.
    let rules = try parseTailoringRules("& a < b")
    #expect(rules.count == 1)
    #expect(rules[0].reset == [0x61])       // 'a'
    #expect(rules[0].relationOperator == .primaryAfter)
    #expect(rules[0].relation == [0x62])    // 'b'
    #expect(!rules[0].starred)
}

@Test func s35_allRelationOperators() throws {
    let rules = try parseTailoringRules("& a = x < y << z <<< w<<<< v")
    #expect(rules.count == 5)
    #expect(rules[0].relationOperator == .equal)
    #expect(rules[1].relationOperator == .primaryAfter)
    #expect(rules[2].relationOperator == .secondaryAfter)
    #expect(rules[3].relationOperator == .tertiaryAfter)
    #expect(rules[4].relationOperator == .quaternaryAfter)
    // All five relations share the same reset.
    #expect(rules.allSatisfy { $0.reset == [0x61] })
}

@Test func s35_starredListForm() throws {
    // The starred form applies the operator to each code point.
    let rules = try parseTailoringRules("& a <<<* bc")
    #expect(rules.count == 1)
    #expect(rules[0].relationOperator == .tertiaryAfter)
    #expect(rules[0].starred)
    #expect(rules[0].relation == [0x62, 0x63]) // 'b', 'c'
}

@Test func s35_escapeSequences() throws {
    // \uhhhh and \Uhhhhhh escapes (exactly 4 and 6 hex digits).
    let rules = try parseTailoringRules("& \\u0041 < \\u0042")
    #expect(rules[0].reset == [0x0041])
    #expect(rules[0].relation == [0x0042])
    let wide = try parseTailoringRules("& \\U01D158 < x")
    #expect(wide[0].reset == [0x1D158])
}

@Test func s35_quotedString() throws {
    // An apostrophe-quoted string holds a syntax character literally.
    let rules = try parseTailoringRules("& 'a b' < c")
    #expect(rules[0].reset == Array("a b".unicodeScalars.map { $0.value }))
}

@Test func s35_prefixAndExpansion() throws {
    // A relation with a prefix (context before) and an expansion.
    let rules = try parseTailoringRules("& a < bc | d / e")
    #expect(rules[0].relation == Array("bc".unicodeScalars.map { $0.value }))
    #expect(rules[0].prefix == Array("d".unicodeScalars.map { $0.value }))
    #expect(rules[0].expansion == Array("e".unicodeScalars.map { $0.value }))
}

@Test func s35_commentsIgnored() throws {
    let rules = try parseTailoringRules("""
    & a < b   # a comment
    & c < d
    """)
    #expect(rules.count == 2)
}