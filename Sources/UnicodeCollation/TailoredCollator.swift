/// M6: applying LDML collation tailoring rules (UTS #35 part 5,
/// "Collation Tailorings").
///
/// A tailoring builds on top of a root collation: the rules add and
/// modify mappings relative to the root's, and each rule builds on the
/// state after all preceding rules. The builder keeps a working table of
/// code point (or contraction) to collation elements, seeded from the
/// root, and applies each rule chain in order.
///
/// The operator algorithm (UTS #35 part 5, "Orderings"):
/// - find the last collation element whose strength is at least the
///   operator's strength; all following elements are removed;
/// - increment that element's weight at the operator's strength;
/// - the new weight must be less than the next weight for the same
///   combination of higher-level weights;
/// - lower-level weights reset to the common values (secondary 0020,
///   tertiary 0002).
///
/// The relation string inherits the modified elements, so a chain's
/// relations build on the previous relation's result.
///
/// Canonical closure: keys are stored NFD-normalized and matched
/// against NFD-normalized input, so canonically equivalent strings map
/// to the same elements (UTS #10 section 7.1).

import UnicodeNormalization

/// A tailoring: a working weight table built by applying a rule set on
/// top of a root collation source.
public struct TailoredCollator: Sendable {
    /// Single-code-point mappings (NFD-normalized keys).
    var singles: [UInt32: [WeightQuad]]
    /// Contraction mappings, grouped by first code point.
    var contractions: [UInt32: [[UInt32]: [WeightQuad]]]
    /// Prefix (context-before) mappings: relation key -> (prefix, quads).
    var prefixes: [[UInt32]: (prefix: [UInt32], quads: [WeightQuad])]
    /// Each tailored key's identity source: the key whose code points
    /// represent it at the identical level. A key mapped with `=` to
    /// another key's elements collates identically to it, so its
    /// identical-level code points are the source's (UTS #35 part 5,
    /// "Tailored Strings").
    var identitySources: [[UInt32]: [UInt32]] = [:]

    /// Sorted level-1 keys for the clamp (built lazily on first use).
    var level1Index: [KeyedQuad]?
    /// Sorted level-2 keys for the clamp.
    var level2Index: [KeyedQuad]?
    /// Sorted level-3 keys for the clamp.
    var level3Index: [KeyedQuad]?
    /// The set of primary weights already used by some element. `[before
    /// N]` placement asks "is this primary free?" in a loop; a Set keeps
    /// that O(1) instead of rebuilding or scanning the level index.
    var usedPrimaries: Set<UInt16> = []
    /// The set of secondary weights already used by some element, for
    /// `[before 2]` placement (the secondary is the level the reset must
    /// move below, since the common secondary 0020 has no slot under it).
    var usedSecondaries: Set<UInt16> = []
    /// The set of tertiary weights already used by some element, for
    /// `[before 3]` placement.
    var usedTertiaries: Set<UInt16> = []
    /// The set of code points whose contractions `[suppressContractions]`
    /// turns off (UTS #35 part 5, "Suppressing Contractions"). A
    /// contraction whose key contains a suppressed code point is not
    /// matched, so its members sort individually.
    var suppressedCodePoints: Set<UInt32> = []

    /// The root source the tailoring builds on.
    public let source: CollationSource
    /// Backwards secondary (UTS #10 D46): compare the second level's
    /// weights in reversed order. Set from a `[backwards 2]` command or
    /// the `kb`/`colbackwards` setting.
    public var backwardsSecondary: Bool = false

    /// Build a tailoring by applying `rules` on the root collation
    /// `source`.
    public init(rules: TailoringRuleSet, source: CollationSource = .ducet) {
        self.source = source
        // A `[backwards 2]` command (or the bare `@`, ICU ticket 9956)
        // switches the second level to backwards comparison (UTS #10
        // D46) for the whole tailoring.
        if rules.commands.contains("backwards 2") {
            self.backwardsSecondary = true
        }
        // A `[suppressContractions [codepoints]]` command turns off the
        // contractions for the listed code points (UTS #35 part 5,
        // "Suppressing Contractions"): a contraction whose key contains a
        // suppressed code point is not matched, so its members sort
        // individually. The argument is a list of code points and
        // `-`-separated ranges, parsed from the command's inner text.
        var suppressed: Set<UInt32> = []
        for command in rules.commands where command.hasPrefix("suppressContractions") {
            let inner = command.dropFirst("suppressContractions".count)
                .trimmingCharacters(in: .whitespaces)
            guard !inner.isEmpty else { continue }
            // The inner text is `[...]` (the nested brackets are kept by
            // the parser); strip them and split on whitespace.
            let body = inner.hasPrefix("[") && inner.hasSuffix("]")
                ? String(inner.dropFirst().dropLast())
                : String(inner)
            suppressed.formUnion(TailoredCollator.parseCodePointList(body))
        }
        self.suppressedCodePoints = suppressed
        // Seed the working table from the root collation.
        var singles: [UInt32: [WeightQuad]] = [:]
        var contractions: [UInt32: [[UInt32]: [WeightQuad]]] = [:]
        switch DUCETLookup.table(source) {
        case .parsed(let entries, _):
            for entry in entries {
                let quads = entry.weights.map {
                    WeightQuad($0.primary, $0.secondary, $0.tertiary)
                }
                // Key the entry by its raw code points, exactly as the
                // root engine does (CollationElements.singles /
                // contractions): the DUCET is indexed by its own keys and
                // the input is NFD-normalized before matching, so
                // NFD-normalizing the keys here would decompose
                // precomposed characters (U+1E91 -> z + circumflex) into
                // spurious contractions.
                let key = entry.scalars
                if key.count == 1 {
                    singles[key[0]] = quads
                } else {
                    contractions[key[0], default: [:]][key] = quads
                }
            }
        case .unparse:
            break
        }
        self.singles = singles
        self.contractions = contractions
        self.prefixes = [:]
        // Seed the used-weight sets from the root collation so `[before
        // N]` placement sees the root's weights as taken at each level.
        var usedPrimaries: Set<UInt16> = []
        var usedSecondaries: Set<UInt16> = []
        var usedTertiaries: Set<UInt16> = []
        for quads in singles.values {
            for q in quads {
                if q.primary != 0 { usedPrimaries.insert(q.primary) }
                if q.secondary != 0 { usedSecondaries.insert(q.secondary) }
                if q.tertiary != 0 { usedTertiaries.insert(q.tertiary) }
            }
        }
        for group in contractions.values {
            for quads in group.values {
                for q in quads {
                    if q.primary != 0 { usedPrimaries.insert(q.primary) }
                    if q.secondary != 0 { usedSecondaries.insert(q.secondary) }
                    if q.tertiary != 0 { usedTertiaries.insert(q.tertiary) }
                }
            }
        }
        self.usedPrimaries = usedPrimaries
        self.usedSecondaries = usedSecondaries
        self.usedTertiaries = usedTertiaries
        // Resolve `[import target]` commands (UTS #35 part 5, "Importing
        // Rules"): each import pulls in the CLDR tailorings for its
        // target, with CLDR's locale fallback, and their rules apply
        // before this rule set's own chains. The imported tailorings' own
        // `[import]` commands are already expanded at generation time, so
        // no recursion is needed here.
        var importedRules = ""
        for command in rules.commands {
            guard command.hasPrefix("import ") else { continue }
            let target = String(command.dropFirst("import ".count))
            guard let parsed = parseImportTarget(target) else { continue }
            var locale = ""
            for ch in parsed.locale {
                locale.append(ch == "-" ? "_" : Character(ch.lowercased()))
            }
            if locale == "und" || locale == "root" { locale = "root" }
            for t in CLDRLocaleTailoring.resolve(locale: locale, type: parsed.type) {
                importedRules += t.rules
                importedRules += "\n"
            }
        }
        if !importedRules.isEmpty {
            let importedSet = (try? parseTailoringRules(importedRules)) ?? TailoringRuleSet(chains: [], commands: [])
            for chain in importedSet.chains {
                apply(chain)
            }
        }
        // Apply the rules in order.
        for chain in rules.chains {
            apply(chain)
        }
    }

    /// Parse a `[suppressContractions]` argument: a whitespace-separated
    /// list of code points and `-`-separated ranges, each a literal
    /// scalar, a `'`-quoted token, or a `\`-escape (the LDML starred-list
    /// syntax, UTS #35 part 5). Returns the code points the list names,
    /// expanding every `-` range inclusively.
    private static func isHexDigitScalar(_ s: Unicode.Scalar) -> Bool {
        (s >= "0" && s <= "9") || (s >= "a" && s <= "f") || (s >= "A" && s <= "F")
    }

    private static func parseCodePointList(_ text: String) -> Set<UInt32> {
        var result: Set<UInt32> = []
        let scalars = Array(text.unicodeScalars)
        var i = 0
        func skipSpace() {
            while i < scalars.count, scalars[i] == " " || scalars[i] == "\t"
                    || scalars[i] == "\n" || scalars[i] == "\r" { i += 1 }
        }
        // Parse one item: a quoted token, a `\`-escape, or a literal.
        func parseItem() -> UInt32? {
            skipSpace()
            guard i < scalars.count else { return nil }
            let s = scalars[i]
            if s == "'" {
                // An apostrophe-quoted token: collect until the closing
                // quote (a doubled quote is a literal).
                i += 1
                var cps: [UInt32] = []
                while i < scalars.count {
                    let c = scalars[i]
                    if c == "'" {
                        if i + 1 < scalars.count, scalars[i + 1] == "'" {
                            cps.append(0x27); i += 2; continue
                        }
                        i += 1
                        break
                    }
                    if c == "\\" {
                        i += 1
                        if i < scalars.count {
                            // A hex escape: \UXXXXXXXX or \uXXXX.
                            var hex = ""
                            if scalars[i] == "U" || scalars[i] == "u" {
                                i += 1
                                while i < scalars.count, isHexDigitScalar(scalars[i]) {
                                    hex.unicodeScalars.append(scalars[i]); i += 1
                                }
                                if let v = UInt32(hex, radix: 16) { cps.append(v) }
                            } else {
                                cps.append(scalars[i].value); i += 1
                            }
                        }
                        continue
                    }
                    cps.append(c.value); i += 1
                }
                return cps.first
            }
            if s == "\\" {
                i += 1
                if i < scalars.count, scalars[i] == "U" || scalars[i] == "u" {
                    i += 1
                    var hex = ""
                    while i < scalars.count, isHexDigitScalar(scalars[i]) {
                        hex.unicodeScalars.append(scalars[i]); i += 1
                    }
                    return UInt32(hex, radix: 16)
                }
                if i < scalars.count {
                    let v = scalars[i].value; i += 1; return v
                }
                return nil
            }
            i += 1
            return s.value
        }
        skipSpace()
        while i < scalars.count {
            guard let first = parseItem() else { break }
            skipSpace()
            var last = first
            if i < scalars.count, scalars[i] == "-" {
                i += 1
                if let second = parseItem() { last = second }
            }
            if first <= last {
                for cp in first...last { result.insert(cp) }
            }
            skipSpace()
        }
        return result
    }

    /// The most recent relation's assigned key and elements, for a
    /// following `[before N]` or logical-position reset that builds on
    /// it.
    var lastRelation: (key: [UInt32], elements: [WeightQuad],
                       logicalPosition: (first: Bool, level: Int)?)?

    /// The elements of the most recent RELATION assigned (not the chain's
    /// reset). The clamp reads them to know the relation's slot is taken,
    /// so an increment onto it renumbers instead of colliding (the
    /// chained-rule blocks 1917/1948: `& a < b < c < d& c < m` places `m`
    /// after `c`'s tailored position, where `d` already sits).
    var lastRelationElements: [WeightQuad]?

    /// The keys assigned as RELATIONS by earlier chains (NFD). The clamp's
    /// chained-rule collision check fires only when the current chain
    /// RESETS one of these keys (a chain building on a previous chain's
    /// relation), keeping the O(table) renumber off the dense-locale hot
    /// path, where increments never reset a previous relation's key.
    var relationKeysAssigned: Set<[UInt32]> = []

    /// The current chain's reset key (NFD), set by `apply` before the
    /// chain's relations are applied. The clamp's chained-rule collision
    /// check fires only when this key is in `relationKeysAssigned`.
    var currentChainReset: [UInt32]?

    /// The slot a `[before N]` placement reserved for its reset, recorded
    /// at build time (decision 0002): a stacked chain on the same reset
    /// key places into the NEXT slot of the same reserved position
    /// instead of re-deriving the placement. Set by `placeBefore`'s near
    /// paths; nil when the last placement did not reserve (dense path,
    /// plain chain, or no `[before N]` at all).
    var reservedPlacement: (level: Int, slot: UInt16)?

    /// The reserved slots of EVERY `[before N]` placement, keyed by the
    /// chain's reset key (NFD) (decision 0002): `reservedPlacement` is
    /// cleared per chain, so a stacked chain that runs after an unrelated
    /// chain still finds the position it must extend. A list per key so a
    /// reset placed at several levels (a stacked chain that DOES reach
    /// `placeBefore`, e.g. after an unrelated chain) keeps one position
    /// per placement instead of overwriting. Set by `apply` after
    /// `resetElements` when the chain's placement reserved a slot.
    var reservedSlots: [[UInt32]: [(level: Int, slot: UInt16)]] = [:]

    /// true when the current chain fired the insert-between exception (a
    /// plain chain that resets its own previous reset key and builds on
    /// the reset's looked-up position); the clamp's O(table) collision
    /// scan is gated on it (blocks 1926/1948/1997), so the scan stays off
    /// the dense-locale hot path.
    var collisionScanEnabled: Bool = false

    /// The sort key of a string under this tailoring.
    public func sortKey(_ string: String, strength: Strength = .tertiary) -> [UInt8] {
        buildSortKey(from: collationElements(string), string: string,
                     strength: strength, variable: .nonIgnorable,
                     backwardsSecondary: backwardsSecondary)
    }

    /// Compare two strings under this tailoring.
    public func compare(_ a: String, _ b: String, strength: Strength = .tertiary) -> ComparisonResult {
        let ka = sortKey(a, strength: strength)
        let kb = sortKey(b, strength: strength)
        if ka == kb { return .orderedSame }
        return lexSortKey(ka, lessThan: kb) ? .orderedAscending : .orderedDescending
    }
}