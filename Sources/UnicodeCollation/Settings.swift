/// M5: collation settings (UTS #35 part 5, "Setting Options").
///
/// A `CollationSettings` value carries the parametric settings a
/// `Collator` applies: the comparison strength, backwards secondary,
/// case level, case first, numeric ordering, and script and group
/// reordering. Each setting matches a CLDR collation keyword (`ks`,
/// `kb`, `kc`, `kf`, `kn`, `kr`).

/// How case is ordered relative to other tertiary distinctions (UTS
/// #35 part 5, "Case First").
public enum CaseFirst: Sendable {
    case off      // case is a normal tertiary difference (the default)
    case upper    // upper case sorts before lower case
    case lower    // lower case sorts before upper case
}

/// The parametric collation settings (UTS #35 part 5, "Setting
/// Options"). The defaults are the CLDR root defaults.
public struct CollationSettings: Sendable {
    /// The comparison strength (`ks`).
    public var strength: Strength
    /// Backwards secondary (`kb`): compare the second level backwards.
    public var backwardsSecondary: Bool
    /// Case level (`kc`): a level of only case characteristics inserted
    /// before the tertiary level.
    public var caseLevel: Bool
    /// Case first (`kf`).
    public var caseFirst: CaseFirst
    /// Numeric ordering (`kn`): runs of decimal digits compare as numbers.
    public var numericOrdering: Bool
    /// Script and group reordering (`kr`): a sequence of reorder codes.
    public var reorder: [String]

    public init(strength: Strength = .tertiary,
                backwardsSecondary: Bool = false,
                caseLevel: Bool = false,
                caseFirst: CaseFirst = .off,
                numericOrdering: Bool = false,
                reorder: [String] = []) {
        self.strength = strength
        self.backwardsSecondary = backwardsSecondary
        self.caseLevel = caseLevel
        self.caseFirst = caseFirst
        self.numericOrdering = numericOrdering
        self.reorder = reorder
    }

    /// The CLDR root defaults: tertiary strength, non-ignorable
    /// variable weighting is handled by the caller, case is a normal
    /// tertiary difference, and no reordering.
    public static let root = CollationSettings()
}