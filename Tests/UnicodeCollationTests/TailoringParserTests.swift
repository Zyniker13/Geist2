import Testing
@testable import UnicodeCollation

// M6: the LDML collation tailoring rule parser (UTS #35 part 5,
// "Collation Tailorings"). Section-numbered tests cover each operator
// and option the syntax provides.

@Test func s35_resetAndRelationOperator() throws {
    // A reset followed by a primary-after relation.
    let set = try parseTailoringRules("& a < b")
    #expect(set.chains.count == 1)
    let chain = set.chains[0]
    #expect(chain.reset == [0x61])       // 'a'
    #expect(chain.relations.count == 1)
    #expect(chain.relations[0].relationOperator == .primaryAfter)
    #expect(chain.relations[0].relation == [0x62])    // 'b'
    #expect(!chain.relations[0].starred)
}

@Test func s35_allRelationOperators() throws {
    let set = try parseTailoringRules("& a = x < y << z <<< w<<<< v")
    #expect(set.chains.count == 1)
    let relations = set.chains[0].relations
    #expect(relations.count == 5)
    #expect(relations[0].relationOperator == .equal)
    #expect(relations[1].relationOperator == .primaryAfter)
    #expect(relations[2].relationOperator == .secondaryAfter)
    #expect(relations[3].relationOperator == .tertiaryAfter)
    #expect(relations[4].relationOperator == .quaternaryAfter)
}

@Test func s35_chainBoundaries() throws {
    // Two resets produce two chains; relations never cross a `&`.
    let set = try parseTailoringRules("""
    & a < b
    & c < d
    """)
    #expect(set.chains.count == 2)
    #expect(set.chains[0].reset == [0x61])
    #expect(set.chains[0].relations.count == 1)
    #expect(set.chains[1].reset == [0x63])
    #expect(set.chains[1].relations.count == 1)
}

@Test func s35_starredListForm() throws {
    // The starred form applies the operator to each code point.
    let set = try parseTailoringRules("& a <<<* bc")
    let relation = set.chains[0].relations[0]
    #expect(relation.relationOperator == .tertiaryAfter)
    #expect(relation.starred)
    #expect(relation.relation.isEmpty)
    #expect(relation.ranges.count == 2)
    #expect(relation.ranges[0].0 == 0x62 && relation.ranges[0].1 == 0x62)
    #expect(relation.ranges[1].0 == 0x63 && relation.ranges[1].1 == 0x63)
}

@Test func s35_starredRangeList() throws {
    // A starred list with `-` ranges: `a-q` is one range.
    let set = try parseTailoringRules("& ſ<<*a-q")
    let relation = set.chains[0].relations[0]
    #expect(relation.starred)
    #expect(relation.ranges.count == 1)
    #expect(relation.ranges[0].0 == 0x61 && relation.ranges[0].1 == 0x71)
}

@Test func s35_escapeSequences() throws {
    // \uhhhh and \Uhhhhhh escapes (exactly 4 and 6 hex digits).
    let set = try parseTailoringRules("& \\u0041 < \\u0042")
    #expect(set.chains[0].reset == [0x0041])
    #expect(set.chains[0].relations[0].relation == [0x0042])
    let wide = try parseTailoringRules("& \\U01D158 < x")
    #expect(wide.chains[0].reset == [0x1D158])
}

@Test func s35_hexEscapeSequences() throws {
    // \xhh escapes (exactly two hex digits), used for control characters.
    let set = try parseTailoringRules("& \\x01 <<< \\u0300")
    #expect(set.chains.count == 1)
    #expect(set.chains[0].reset == [0x01])
    #expect(set.chains[0].relations[0].relationOperator == .tertiaryAfter)
    #expect(set.chains[0].relations[0].relation == [0x0300])
    let nul = try parseTailoringRules("& \\x00 < \\x01")
    #expect(nul.chains[0].reset == [0x00])
    #expect(nul.chains[0].relations[0].relation == [0x01])
    // A reset with no relation produces an empty chain.
    let bare = try parseTailoringRules("& \\x01")
    #expect(bare.chains.count == 1)
    #expect(bare.chains[0].relations.isEmpty)
}

@Test func s35_quotedString() throws {
    // An apostrophe-quoted string holds a syntax character literally.
    let set = try parseTailoringRules("& 'a b' < c")
    #expect(set.chains[0].reset == Array("a b".unicodeScalars.map { $0.value }))
}

@Test func s35_prefixAndExpansion() throws {
    // A relation with a prefix (context before) and an expansion. The
    // LDML syntax is `prefix | relation`: the string before the bar is
    // the pre-context, the string after it is the relation that is
    // mapped (UTS #35 part 5, "Context Before").
    let set = try parseTailoringRules("& a < bc | d / e")
    let relation = set.chains[0].relations[0]
    #expect(relation.relation == Array("d".unicodeScalars.map { $0.value }))
    #expect(relation.prefix == Array("bc".unicodeScalars.map { $0.value }))
    #expect(relation.expansion == Array("e".unicodeScalars.map { $0.value }))
}

@Test func s35_commands() throws {
    // Commands attach to the chain (before/first/last) or stand alone
    // (import, reorder, settings).
    let set = try parseTailoringRules("""
    [import de]
    &[before 2] a << à
    [reorder Latn]
    """)
    #expect(set.commands == ["import de", "reorder Latn"])
    #expect(set.chains.count == 1)
    #expect(set.chains[0].commands == ["before 2"])
    #expect(set.chains[0].reset == Array("a".unicodeScalars.map { $0.value }))
}

@Test func s35_commentsIgnored() throws {
    let set = try parseTailoringRules("""
    & a < b   # a comment
    & c < d
    """)
    #expect(set.chains.count == 2)
}

@Test func s35_testTitleLinesIgnored() throws {
    // A "** test: ..." title line is not rule syntax and is skipped.
    let set = try parseTailoringRules("""
    ** test: simple contractions
    & a < b
    """)
    #expect(set.chains.count == 1)
    #expect(set.chains[0].reset == [0x61])
}

@Test func s35_chainSeparatorWithoutWhitespace() throws {
    // A `&` starts a new chain even with no whitespace before it.
    let set = try parseTailoringRules("& a < b < c < d& r < c")
    #expect(set.chains.count == 2)
    #expect(set.chains[0].reset == [0x61])
    #expect(set.chains[0].relations.count == 3)  // b, c, d
    #expect(set.chains[1].reset == [0x72])       // 'r'
    #expect(set.chains[1].relations.count == 1)  // c
}

@Test func s35_atSignIsBackwards2() throws {
    // A bare `@` is equivalent to `[backwards 2]` (ICU ticket 9956).
    let set = try parseTailoringRules("&b<a @ &v<<w")
    #expect(set.commands.contains("backwards 2"))
    #expect(set.chains.count == 2)
    #expect(set.chains[0].reset == [0x62])  // 'b'
    #expect(set.chains[1].reset == [0x76])  // 'v'
}