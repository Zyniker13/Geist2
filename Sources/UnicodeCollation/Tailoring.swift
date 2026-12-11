/// M6: the LDML collation tailoring rule syntax (UTS #35 part 5,
/// "Collation Tailorings").
///
/// A tailoring is a sequence of rule chains. Each chain is a reset
/// (`& string`, optionally preceded by `[before N]` or other commands)
/// followed by one or more relations. Each relation maps its string to
/// collation elements relative to the elements established by the reset
/// or, for later relations, the previous relation:
///
/// - `=`   map the string to the current collation elements exactly;
/// - `<`   primary-after (increment the primary weight);
/// - `<<`  secondary-after (increment the secondary weight);
/// - `<<<` tertiary-after (increment the tertiary weight);
/// - `<<<<` quaternary-after (increment the fourth weight).
///
/// A trailing `*` on an operator applies it to each code point of the
/// following string individually (the starred list form; the string may
/// use `-` to establish code point ranges). A relation string may carry
/// a prefix (`| context`) and an expansion (`/ ext`).

/// A parsed tailoring rule set: the chains plus any standalone
/// `[command]` lines (imports, reorders, settings).
public struct TailoringRuleSet: Sendable {
    /// The rule chains, in order.
    public let chains: [TailoringChain]
    /// Standalone `[...]` commands (import, reorder, settings, ...),
    /// without the brackets, in order.
    public let commands: [String]
}

/// One rule chain: a reset position and the relations that build on it.
public struct TailoringChain: Sendable {
    /// Commands attached to the reset, such as `before 2` or
    /// `first primary ignorable` (without the brackets).
    public let commands: [String]
    /// The reset position's code points.
    public let reset: [UInt32]
    /// The relations, in order; each builds on the previous one's
    /// collation elements (UTS #35 part 5, "Orderings").
    public let relations: [TailoringRelation]
}

/// One relation of a chain: an operator applied to a relation string,
/// with an optional prefix (context before) and expansion.
public struct TailoringRelation: Sendable {
    /// The relation operator.
    public let relationOperator: RelationOperator
    /// The relation string's code points (empty for a starred relation,
    /// which uses `ranges` instead).
    public let relation: [UInt32]
    /// true when the operator's `*` form applies it to each code point.
    public let starred: Bool
    /// The starred list's code point ranges (inclusive), or empty.
    public let ranges: [(UInt32, UInt32)]
    /// The prefix (context before) code points, or empty.
    public let prefix: [UInt32]
    /// The expansion code points, or empty.
    public let expansion: [UInt32]
}

/// The relation operators (UTS #35 part 5, "Specifying Collation
/// Ordering").
public enum RelationOperator: Sendable {
    case equal          // =
    case primaryAfter   // <
    case secondaryAfter // <<
    case tertiaryAfter  // <<<
    case quaternaryAfter // <<<<
}