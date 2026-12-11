/// M6: the LDML collation tailoring rule syntax (UTS #35 part 5,
/// "Collation Tailorings").
///
/// A tailoring is a sequence of rule chains. Each chain is a reset
/// (`& string`) followed by one or more relations (operator + string).
/// The operators place the relation string's collation elements relative
/// to the reset position's:
///
/// - `=`   map the string to the current collation elements exactly;
/// - `<`   primary-after (increment the primary weight);
/// - `<<`  secondary-after (increment the secondary weight);
/// - `<<<` tertiary-after (increment the tertiary weight);
/// - `<<<<` quaternary-after (increment the fourth weight).
///
/// A trailing `*` on an operator applies it to each code point of the
/// following string individually (the starred list form). A relation
/// string may carry a prefix (`| context`) and an expansion (`/ ext`).

/// One tailoring rule: a relation operator applied to a relation string,
/// with an optional prefix (context before) and expansion.
public struct TailoringRule: Sendable {
    /// The reset position this relation is relative to (a string mapped
    /// to collation elements by the current state).
    public let reset: [UInt32]
    /// The relation operator.
    public let relationOperator: RelationOperator
    /// The relation string's code points.
    public let relation: [UInt32]
    /// true when the operator's `*` form applies it to each code point.
    public let starred: Bool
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