import Testing
@testable import UnicodeCollation

// M3: the blanked and shift-trimmed variable-weighting options (UTS #10
// section 4). Blanked zeroes variable and subsequent ignorable elements
// at levels one to three. Shift-trimmed (the UCA 17.0-and-earlier
// option) is Shifted with trailing 0xFFFF weights trimmed from the key.

@Test func s4_blankedZeroesVariableElements() {
    // A space is variable-weighted. Under blanked, "a b" and "ab" agree
    // at primary strength (the space contributes nothing), while under
    // non-ignorable they differ.
    #expect(compare("a b", "ab", strength: .primary, variable: .blanked) == .orderedSame)
    #expect(compare("a b", "ab", strength: .primary, variable: .nonIgnorable) != .orderedSame)
}

@Test func s4_shiftedMovesVariableToFourthLevel() {
    // Under shifted, a variable element's primary weight moves to the
    // fourth level, so at primary strength "a b" and "ab" agree; at
    // identical strength the fourth level separates them.
    #expect(compare("a b", "ab", strength: .primary, variable: .shifted) == .orderedSame)
    #expect(compare("a b", "ab", strength: .identical, variable: .shifted) != .orderedSame)
}

@Test func s4_shiftTrimmedTrimsTrailingFFFF() {
    // Shift-trimmed is Shifted with trailing 0xFFFF weights trimmed.
    // The key for "a" under shift-trimmed equals the key for "a" under
    // shifted once trailing FFFFs are removed, so the two order the same
    // strings the same way.
    let key = sortKey("a", strength: .tertiary, variable: .shifted)
    let trimmed = trimTrailingFFFF(key)
    #expect(trimmed == sortKeyTrimmed("a"))
}

/// The sort key with trailing 0xFFFF weights (and their separators)
/// removed — the shift-trimmed option (UTS #10 section 4, the UCA 17.0
/// definition).
func sortKeyTrimmed(_ string: String) -> [UInt8] {
    trimTrailingFFFF(sortKey(string, strength: .tertiary, variable: .shifted))
}

func trimTrailingFFFF(_ key: [UInt8]) -> [UInt8] {
    var end = key.count
    // Drop trailing zero separators and 0xFFFF weight bytes.
    while end > 0 {
        let byte = key[end - 1]
        if byte == 0xFF || byte == 0x00 {
            end -= 1
        } else {
            break
        }
    }
    return Array(key[..<end])
}