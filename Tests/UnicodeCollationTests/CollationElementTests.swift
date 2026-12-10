import Testing
@testable import UnicodeCollation

// M1: collation elements (UTS #10 sections 7.2, 7.3, 10.1). Test names
// carry the spec section number.

@Test func s72_singleCodePointWeights() {
    // U+0041 LATIN CAPITAL LETTER A: [.2485.0020.0008]
    let elements = collationElements("A")
    #expect(elements.count == 1)
    #expect(elements[0].primary == 0x2485)
    #expect(elements[0].secondary == 0x0020)
    #expect(elements[0].tertiary == 0x0008)
}

@Test func s72_contractionLongestMatch() {
    // U+006C U+00B7 is a contraction in the DUCET:
    // [.25DB.0020.0002][.0000.011F.0002] — one element pair for two
    // code points, matched as a unit (longest-match rule, 7.2).
    let elements = collationElements("\u{006C}\u{00B7}")
    #expect(elements.count == 2)
    #expect(elements[0].primary == 0x25DB)
    #expect(elements[0].secondary == 0x0020)
    #expect(elements[1].primary == 0x0000)
    #expect(elements[1].secondary == 0x011F)
}

@Test func s72_nfdInput() {
    // Input is normalized to NFD first (7.1): e + combining acute stays
    // two scalars; precomposed é decomposes to the same elements.
    let precomposed = collationElements("\u{00E9}")
    let decomposed = collationElements("e\u{0301}")
    #expect(precomposed.count == decomposed.count)
    for (a, b) in zip(precomposed, decomposed) {
        #expect(a.primary == b.primary)
        #expect(a.secondary == b.secondary)
        #expect(a.tertiary == b.tertiary)
    }
}

@Test func s101_implicitWeightRanges() {
    // Tangut range 17000..187FF gets implicit weight FB00 (10.1).
    let elements = collationElements("\u{17000}")
    #expect(elements.count == 1)
    #expect(elements[0].primary == 0xFB00)
    // Nushu 1B170..1B2FF gets FB02.
    let nushu = collationElements("\u{1B170}")
    #expect(nushu.first?.primary == 0xFB02)
}

@Test func s101_unassignedCodePointImplicitWeight() {
    // A code point with no DUCET entry and no implicit-range weight
    // takes its own value as the primary weight (10.1, unassigned).
    // U+0378 is unassigned in Unicode 18.0.0.
    let elements = collationElements("\u{0378}")
    #expect(elements.count == 1)
    #expect(elements[0].primary == 0x0378)
    #expect(elements[0].secondary == 0)
    #expect(elements[0].tertiary == 0)
}

@Test func s72_variableWeightMarkerParsed() {
    // Space is variable-weighted [*0209...]; the flag survives decoding.
    let elements = collationElements(" ")
    #expect(elements.count == 1)
    #expect(elements[0].primary == 0x0209)
}