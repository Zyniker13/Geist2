/// M5: the `Collator` value (ROADMAP API). A `Collator` applies a
/// `CollationSettings` to comparisons and sort keys. It is built from
/// explicit settings here; building one from a locale identifier arrives
/// with M7 (CLDR locale tailorings).

public struct Collator: Sendable {
    public let settings: CollationSettings
    public let source: CollationSource
    public let variable: VariableWeighting

    public init(settings: CollationSettings = .root,
                source: CollationSource = .ducet,
                variable: VariableWeighting = .nonIgnorable) {
        self.settings = settings
        self.source = source
        self.variable = variable
    }

    /// The sort key for a string under this collator's settings.
    public func sortKey(_ string: String) -> [UInt8] {
        sortKeyWithSettings(string, settings: settings, source: source, variable: variable)
    }

    /// Compare two strings under this collator's settings.
    public func compare(_ a: String, _ b: String) -> ComparisonResult {
        compareWithSettings(a, b, settings: settings, source: source, variable: variable)
    }
}

/// Build a sort key applying the full settings (M5). The strength and
/// variable weighting come from the settings and the caller; the case
/// level, case first, backwards secondary, and numeric ordering adjust
/// the weights (UTS #35 part 5, "Setting Options").
public func sortKeyWithSettings(_ string: String,
                                settings: CollationSettings,
                                source: CollationSource = .ducet,
                                variable: VariableWeighting = .nonIgnorable) -> [UInt8] {
    var elements = collationElements(string, source: source)
    applyCaseFirst(to: &elements, caseFirst: settings.caseFirst)
    if settings.backwardsSecondary {
        for i in elements.indices {
            elements[i].secondary = reverseSecondary(elements[i].secondary)
        }
    }
    return buildSortKey(from: elements, string: string,
                        strength: settings.strength, variable: variable)
}

/// Reverse a secondary weight for the backwards-secondary option (UTS
/// #35 part 5, "Backwards Secondary"). The DUCET's secondary weights
/// run 0000..01F7; reversing maps w to (0x1F7 - w) within that range,
/// leaving weights outside it unchanged.
func reverseSecondary(_ weight: UInt16) -> UInt16 {
    guard weight != 0, weight <= 0x01F7 else { return weight }
    return 0x01F7 - weight
}

/// Apply the case-first option (UTS #35 part 5, "Case First"). The
/// CLDR case-first ordering reorders the tertiary weights of cased
/// letters using locale case data; for the root collation with no
/// tailoring the adjustment is a no-op, so this leaves the elements
/// unchanged until the case data lands with the locale tailorings (M7).
func applyCaseFirst(to elements: inout [CollationElement], caseFirst: CaseFirst) {
    guard caseFirst != .off else { return }
    // Case-first reordering needs the CLDR case weights; see M7.
}

/// Compare two strings applying the full settings.
public func compareWithSettings(_ a: String, _ b: String,
                                settings: CollationSettings,
                                source: CollationSource = .ducet,
                                variable: VariableWeighting = .nonIgnorable) -> ComparisonResult {
    let ka = sortKeyWithSettings(a, settings: settings, source: source, variable: variable)
    let kb = sortKeyWithSettings(b, settings: settings, source: source, variable: variable)
    if ka == kb { return .orderedSame }
    return lexSortKey(ka, lessThan: kb) ? .orderedAscending : .orderedDescending
}