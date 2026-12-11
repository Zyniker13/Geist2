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

/// true when `a` sorts before `b` lexicographically by code point.
func lessKeys(_ a: [UInt32], _ b: [UInt32]) -> Bool {
    let count = min(a.count, b.count)
    var i = 0
    while i < count {
        if a[i] != b[i] { return a[i] < b[i] }
        i += 1
    }
    return a.count < b.count
}

/// One weight quadruple: the four collation levels.
struct WeightQuad: Sendable {
    var primary: UInt16
    var secondary: UInt16
    var tertiary: UInt16
    var quaternary: UInt16

    init(_ primary: UInt16, _ secondary: UInt16, _ tertiary: UInt16,
         _ quaternary: UInt16 = 0) {
        self.primary = primary
        self.secondary = secondary
        self.tertiary = tertiary
        self.quaternary = quaternary
    }

    /// The highest level with a nonzero weight (1...4), or 0 for an
    /// ignorable element.
    var strength: Int {
        if quaternary != 0 { return 4 }
        if tertiary != 0 { return 3 }
        if secondary != 0 { return 2 }
        if primary != 0 { return 1 }
        return 0
    }

    /// The weight at `level` (1...4).
    func weight(atLevel level: Int) -> UInt16 {
        switch level {
        case 1: return primary
        case 2: return secondary
        case 3: return tertiary
        case 4: return quaternary
        default: return 0
        }
    }

    /// Set the weight at `level` (1...4).
    mutating func setWeight(_ value: UInt16, atLevel level: Int) {
        switch level {
        case 1: primary = value
        case 2: secondary = value
        case 3: tertiary = value
        case 4: quaternary = value
        default: break
        }
    }
}

/// A key's position in the order: its weight quadruple and the key it
/// belongs to.
struct KeyedQuad: Sendable {
    let key: [UInt32]
    let quad: WeightQuad
}

/// A tailoring: a working weight table built by applying a rule set on
/// top of a root collation source.
public struct TailoredCollator: Sendable {
    /// Single-code-point mappings (NFD-normalized keys).
    private var singles: [UInt32: [WeightQuad]]
    /// Contraction mappings, grouped by first code point.
    private var contractions: [UInt32: [[UInt32]: [WeightQuad]]]
    /// Prefix (context-before) mappings: relation key -> (prefix, quads).
    private var prefixes: [[UInt32]: (prefix: [UInt32], quads: [WeightQuad])]
    /// Each tailored key's identity source: the key whose code points
    /// represent it at the identical level. A key mapped with `=` to
    /// another key's elements collates identically to it, so its
    /// identical-level code points are the source's (UTS #35 part 5,
    /// "Tailored Strings").
    private var identitySources: [[UInt32]: [UInt32]] = [:]

    /// Sorted level-1 keys for the clamp (built lazily on first use).
    private var level1Index: [KeyedQuad]?
    /// Sorted level-2 keys for the clamp.
    private var level2Index: [KeyedQuad]?
    /// Sorted level-3 keys for the clamp.
    private var level3Index: [KeyedQuad]?
    /// The set of primary weights already used by some element. `[before
    /// N]` placement asks "is this primary free?" in a loop; a Set keeps
    /// that O(1) instead of rebuilding or scanning the level index.
    private var usedPrimaries: Set<UInt16> = []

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
        // Seed the used-primary set from the root collation so `[before
        // N]` placement sees the root's primaries as taken.
        var usedPrimaries: Set<UInt16> = []
        for quads in singles.values {
            for q in quads where q.primary != 0 { usedPrimaries.insert(q.primary) }
        }
        for group in contractions.values {
            for quads in group.values {
                for q in quads where q.primary != 0 { usedPrimaries.insert(q.primary) }
            }
        }
        self.usedPrimaries = usedPrimaries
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

    /// NFD-normalize a code point sequence (canonical closure).
    private static func nfd(_ scalars: [UInt32]) -> [UInt32] {
        var string = String()
        for scalar in scalars {
            if let s = Unicode.Scalar(scalar) { string.unicodeScalars.append(s) }
        }
        let nfd = UnicodeNormalization.normalize(string, to: .nfd)
        return nfd.unicodeScalars.map { $0.value }
    }

    /// NFD-normalize this instance's code point sequence.
    private func nfd(_ scalars: [UInt32]) -> [UInt32] {
        Self.nfd(scalars)
    }

    /// Apply one rule chain to the working table.
    private mutating func apply(_ chain: TailoringChain) {
        // The chain's logical-position command, if any, so a following
        // chain using the same position builds on this result.
        var chainLogicalPosition: (first: Bool, level: Int)?
        for command in chain.commands {
            if let lp = parseLogicalPosition(command) { chainLogicalPosition = lp }
        }
        // The reset position maps to the current collation elements.
        var current = resetElements(chain)
        var lastAssigned: [WeightQuad]?
        for relation in chain.relations {
            if relation.starred {
                // The starred form applies the operator to each code
                // point of the list individually, each after the
                // previous: `& p <<<* PｐＰ` is `& p <<< P <<< ｐ <<< Ｐ`
                // (UTS #35 part 5, "Abbreviating Ordering
                // Specifications"). Each code point increments the
                // running elements, so the list orders consecutively.
                var running = current
                for (start, end) in relation.ranges {
                    var cp = start
                    while cp <= end {
                        running = applyOperator(relation.relationOperator, to: running)
                        assign([cp], to: running, prefix: relation.prefix)
                        cp += 1
                    }
                }
                current = running
                lastAssigned = running
            } else {
                let modified = applyOperator(relation.relationOperator, to: current)
                // An `=` relation maps the relation string to the reset
                // key's elements exactly, so the relation string also
                // collates identically to the reset key (UTS #35 part 5,
                // "Tailored Strings"): record the reset key as the
                // relation string's identity source.
                let identity = relation.relationOperator == .equal ? chain.reset : nil
                assign(relation.relation, to: modified, prefix: relation.prefix,
                       expansion: relation.expansion, identitySource: identity)
                // The next relation builds on this relation's elements.
                current = modified
                lastAssigned = modified
            }
        }
        // Remember this chain's reset key and final elements so a
        // following `[before N]` chain resetting the same string builds
        // on it (UTS #35 part 5: each relation uses and modifies the
        // elements of the immediately preceding reset position or
        // relation), instead of re-deriving from the stale table. For a
        // logical-position chain the reset is empty, so key it by the
        // logical position itself.
        if let quad = lastAssigned {
            if let lp = chainLogicalPosition {
                lastRelation = (key: [], elements: quad, logicalPosition: lp)
            } else if !chain.reset.isEmpty {
                lastRelation = (key: chain.reset, elements: quad, logicalPosition: nil)
            }
        }
    }

    /// The most recent relation's assigned key and elements, for a
    /// following `[before N]` or logical-position reset that builds on
    /// it.
    private var lastRelation: (key: [UInt32], elements: [WeightQuad],
                               logicalPosition: (first: Bool, level: Int)?)?

    /// The reset position's collation elements, honouring `[before N]`
    /// and the logical-position commands.
    private func resetElements(_ chain: TailoringChain) -> [WeightQuad] {
        // A `[before N]` command places the reset at a position before
        // the reset string's own weight at level N, so the following
        // relation (at the same strength) lands just below it.
        var beforeLevel: Int?
        // A `[first/last <level> ignorable]` command (UTS #35 part 5,
        // "Specifying Logical Positions") maps the reset to a single CE
        // at the boundary of the given weight class, so the following
        // relation lands just past that boundary.
        var logicalPosition: (first: Bool, level: Int)?
        for command in chain.commands {
            if command.hasPrefix("before ") {
                let rest = command.dropFirst("before ".count)
                if let n = Int(rest.trimmingCharacters(in: .whitespaces)), (1...3).contains(n) {
                    beforeLevel = n
                }
            } else if let lp = parseLogicalPosition(command) {
                logicalPosition = lp
            }
        }
        // A logical-position reset maps to a single boundary CE; the
        // reset string itself is not looked up. Each special reset
        // position adjusts to the effects of preceding rules (UTS #35
        // part 5, "Specifying Logical Positions"): when the previous
        // chain used the same logical position, build on its result so
        // consecutive rules stack instead of colliding on one weight.
        if let lp = logicalPosition {
            if let last = lastRelation, let lastLP = last.logicalPosition,
               lastLP.first == lp.first && lastLP.level == lp.level,
               let prev = last.elements.last {
                return [prev]
            }
            if let boundary = logicalBoundaryCE(first: lp.first, level: lp.level) {
                return [boundary]
            }
        }
        let elements = lookup(chain.reset)
        guard !elements.isEmpty else { return elements }
        // When the previous chain assigned the same reset key, build on
        // its result directly (UTS #35 part 5: each relation uses and
        // modifies the elements of the immediately preceding reset
        // position or relation), instead of re-deriving from the root
        // table. This applies to EVERY chain that resets the same string,
        // with or without a `[before N]` command: a second `& a < m`
        // after `& a < b < c < d` builds on `d`'s position, so `m` lands
        // after `d` rather than colliding with it on `a`'s root weight
        // (the chained-rule blocks 1917, 1948). Consecutive `[before N]`
        // rules then stack instead of colliding.
        if let last = lastRelation, last.key == chain.reset {
            return last.elements
        }
        guard let level = beforeLevel else { return elements }
        // Place the reset before the reset string at the PRIMARY level:
        // the relation lands below the reset string's primary weight,
        // and the `[before N]` strength decides which level the
        // following relation distinguishes at. Decrement the primary
        // weight to an available slot below the reset string's, so a
        // following `<`/`<<`/`<<<` relation lands between the reset and
        // the reset string rather than on it. (The reset string's common
        // secondary 0020 is the minimum, so decrementing the secondary
        // would have no slot below it.)
        var index = elements.count - 1
        while index >= 0 && elements[index].strength < 1 { index -= 1 }
        guard index >= 0 else { return elements }
        var quad = elements[index]
        let w = quad.primary
        guard w > 0 else { return elements }
        // Find the largest primary weight below `w` that is not already
        // used by some element.
        var target = w - 1
        while target > 0 && isPrimaryTaken(target) {
            target -= 1
        }
        if target == 0 {
            // No slot below: keep the reset at the reset string's own
            // weight; the relation will then land above it.
            return elements
        }
        quad.primary = target
        var result = Array(elements[0...index])
        result[result.count - 1] = quad
        return result
    }

    /// Parse a `[first/last <level> ignorable]` logical-position command
    /// (UTS #35 part 5, "Specifying Logical Positions"). Returns the
    /// direction (first/last) and the level (1, 2, or 3), or nil.
    private func parseLogicalPosition(_ command: String) -> (first: Bool, level: Int)? {
        let lower = command.lowercased()
        let first: Bool
        if lower.hasPrefix("first ") {
            first = true
        } else if lower.hasPrefix("last ") {
            first = false
        } else {
            return nil
        }
        let rest = lower.dropFirst(first ? "first ".count : "last ".count)
        // The level word: primary, secondary, tertiary (also variable,
        // regular, trailing, implicit — those are not ignorable classes).
        let level: Int
        if rest.hasPrefix("primary ") {
            level = 1
        } else if rest.hasPrefix("secondary ") {
            level = 2
        } else if rest.hasPrefix("tertiary ") {
            level = 3
        } else {
            return nil
        }
        // Only the ignorable classes are supported here.
        guard rest.hasSuffix("ignorable") else { return nil }
        return (first, level)
    }

    /// The boundary collation element for a logical position (UTS #35
    /// part 5, "Specifying Logical Positions"). `first` selects the
    /// lowest (true) or highest (false) CE of the `level` weight class;
    /// the returned CE is that boundary CE itself, carrying its
    /// higher-level weights, so a following relation increments just past
    /// the boundary at every level the boundary occupies. (A relation
    /// that sorts after the last primary ignorable must clear that
    /// ignorable's secondary/tertiary weights too, not just its primary.)
    private func logicalBoundaryCE(first: Bool, level: Int) -> WeightQuad? {
        var best: WeightQuad?
        func consider(_ q: WeightQuad) {
            guard isIgnorableAtLevel(q, level: level) else { return }
            guard let b = best else { best = q; return }
            // Order the ignorable CEs by their weights from `level`
            // upward; `first` picks the lowest, otherwise the highest.
            let cmp = compareQuads(q, b, fromLevel: level)
            if first {
                if cmp < 0 { best = q }
            } else {
                if cmp > 0 { best = q }
            }
        }
        for quads in singles.values {
            for q in quads { consider(q) }
        }
        for group in contractions.values {
            for quads in group.values {
                for q in quads { consider(q) }
            }
        }
        return best
    }

    /// Compare two ignorable CEs from `level` upward (levels `level`...4),
    /// returning a `ComparisonResult`-style Int: negative when `a` sorts
    /// before `b`, 0 when equal, positive when after.
    private func compareQuads(_ a: WeightQuad, _ b: WeightQuad, fromLevel level: Int) -> Int {
        for l in level...4 {
            let wa = a.weight(atLevel: l)
            let wb = b.weight(atLevel: l)
            if wa != wb { return wa < wb ? -1 : 1 }
        }
        return 0
    }

    /// true when `quad` is ignorable at `level` — its weight at `level`
    /// is 0 (the level is "ignored") and at least one higher level carries
    /// a weight, so the CE is not completely ignorable. Per the UCA table
    /// (UTS #35 part 5, "Specifying Logical Positions"): a primary
    /// ignorable has p = ignore (primary 0, e.g. most combining marks); a
    /// secondary ignorable has p, s = ignore; a tertiary ignorable has
    /// p, s, t = ignore.
    private func isIgnorableAtLevel(_ quad: WeightQuad, level: Int) -> Bool {
        guard quad.weight(atLevel: level) == 0 else { return false }
        for l in (level + 1)...4 where quad.weight(atLevel: l) != 0 { return true }
        return false
    }

    /// true when `primary` is already used as a primary weight by some
    /// element in the working table. O(1) via the used-primary set:
    /// `[before N]` placement asks this in a loop, and a full scan or a
    /// rebuilt index per call made the large tailorings take minutes.
    private func isPrimaryTaken(_ primary: UInt16) -> Bool {
        usedPrimaries.contains(primary)
    }

    /// true when `weight` at `level` is already used by some element with
    /// the same combination of higher-level weights as `quad`.
    private func isWeightTaken(_ weight: UInt16, level: Int, quad: WeightQuad) -> Bool {
        for q in singles.values {
            for e in q where e.weight(atLevel: level) == weight {
                if sameHigherCombination(e, of: quad, level: level) { return true }
            }
        }
        for group in contractions.values {
            for quads in group.values {
                for e in quads where e.weight(atLevel: level) == weight {
                    if sameHigherCombination(e, of: quad, level: level) { return true }
                }
            }
        }
        return false
    }

    /// Apply one relation operator to the current elements.
    private mutating func applyOperator(_ op: RelationOperator, to elements: [WeightQuad]) -> [WeightQuad] {
        switch op {
        case .equal:
            return elements
        case .primaryAfter:
            return increment(elements, level: 1)
        case .secondaryAfter:
            return increment(elements, level: 2)
        case .tertiaryAfter:
            return increment(elements, level: 3)
        case .quaternaryAfter:
            return increment(elements, level: 4)
        }
    }

    /// The increment step of the operator algorithm (UTS #35 part 5,
    /// "Orderings").
    private mutating func increment(_ elements: [WeightQuad], level: Int) -> [WeightQuad] {
        // Find the last element whose strength is at least `level`. When
        // there is none (the reset is ignorable or empty), the spec says
        // to reset to a single completely-ignorable CE and then
        // increment it, so the relation string lands just above the
        // ignorable at the operator's level.
        var index = elements.count - 1
        while index >= 0 && elements[index].strength < level { index -= 1 }
        var quad: WeightQuad
        var result: [WeightQuad]
        if index >= 0 {
            quad = elements[index]
            result = Array(elements[0...index])
        } else {
            quad = WeightQuad(0, 0, 0)
            result = [quad]
        }
        let w = quad.weight(atLevel: level)
        quad.setWeight(w &+ 1, atLevel: level)
        // Reset the lower-level weights to the common values (UTS #35
        // part 5): the common secondary is 0020 and the common tertiary
        // is 0002.
        if level == 1 { quad.secondary = 0x0020; quad.tertiary = 0x0002 }
        if level == 2 { quad.tertiary = 0x0002 }
        // A tertiary-after increment clears any fourth-level weight (the
        // new CE carries no quaternary distinction); a quaternary-after
        // increment must NOT clear the weight it just set.
        if level == 3 { quad.quaternary = 0 }
        // The new weight must be less than the next weight for the same
        // combination of higher-level weights; clamp to the next
        // available slot.
        clamp(&quad, level: level)
        // All following elements are removed.
        result[result.count - 1] = quad
        return result
    }

    /// Clamp the incremented weight so it stays below the next weight at
    /// its level for the same higher-level combination. When no gap
    /// exists, place it above the highest weight at its level.
    private mutating func clamp(_ quad: inout WeightQuad, level: Int) {
        let weight = quad.weight(atLevel: level)
        if let next = nextWeightAbove(quad, level: level), weight >= next {
            if next > weight {
                quad.setWeight(next - 1, atLevel: level)
            } else {
                quad.setWeight(maxWeightAtLevel(level) &+ 1, atLevel: level)
            }
        }
    }

    /// Ensure the level indexes are built.
    private mutating func buildIndexesIfNeeded() {
        if level1Index == nil { level1Index = buildLevelIndex(1) }
        if level2Index == nil { level2Index = buildLevelIndex(2) }
        if level3Index == nil { level3Index = buildLevelIndex(3) }
    }

    /// Build a sorted index of (key, weight) at `level` across the whole
    /// working table. Built once, on first clamp.
    private func buildLevelIndex(_ level: Int) -> [KeyedQuad] {
        var items: [KeyedQuad] = []
        items.reserveCapacity(singles.count)
        for (key, quads) in singles {
            for q in quads where q.weight(atLevel: level) != 0 {
                items.append(KeyedQuad(key: [key], quad: q))
            }
        }
        for group in contractions.values {
            for (key, quads) in group {
                for q in quads where q.weight(atLevel: level) != 0 {
                    items.append(KeyedQuad(key: key, quad: q))
                }
            }
        }
        items.sort { a, b in
            let wa = a.quad.weight(atLevel: level)
            let wb = b.quad.weight(atLevel: level)
            if wa != wb { return wa < wb }
            return lessKeys(a.key, b.key)
        }
        return items
    }

    /// The largest weight at `level` across the working table.
    private mutating func maxWeightAtLevel(_ level: Int) -> UInt16 {
        buildIndexesIfNeeded()
        var best: UInt16 = 0
        let index: [KeyedQuad]
        switch level {
        case 1: index = level1Index!
        case 2: index = level2Index!
        case 3: index = level3Index!
        default:
            // Level 4 is rare; scan the table directly.
            for q in singles.values { for e in q { if e.quaternary > best { best = e.quaternary } } }
            for group in contractions.values {
                for q in group.values { for e in q { if e.quaternary > best { best = e.quaternary } } }
            }
            return best
        }
        if let last = index.last { best = last.quad.weight(atLevel: level) }
        return best
    }

    /// The smallest weight at `level`, across all current elements, that
    /// is greater than `quad`'s weight at `level` among elements with
    /// the same combination of higher-level weights, or nil.
    private mutating func nextWeightAbove(_ quad: WeightQuad, level: Int) -> UInt16? {
        buildIndexesIfNeeded()
        let mine = quad.weight(atLevel: level)
        let index: [KeyedQuad]
        switch level {
        case 1: index = level1Index!
        case 2: index = level2Index!
        case 3: index = level3Index!
        default: return nil
        }
        // Walk the sorted index for weights greater than `mine` that
        // share the higher-level combination. Binary-search the first
        // entry with a weight above `mine`, so the scan starts near the
        // increment instead of walking the whole 40k-entry index: with
        // large tailorings (thousands of increments) the linear walk was
        // the builder's hot path.
        var best: UInt16?
        var lo = 0
        var hi = index.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if index[mid].quad.weight(atLevel: level) <= mine {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        var i = lo
        while i < index.count {
            let w = index[i].quad.weight(atLevel: level)
            if w <= mine { i += 1; continue }
            if best != nil { break } // sorted: the first is the smallest
            if sameHigherCombination(index[i].quad, of: quad, level: level) {
                best = w
            }
            i += 1
        }
        return best
    }

    /// true when `other` has the same combination of higher-level
    /// weights as `quad` at `level` (every level below `level` matches).
    private func sameHigherCombination(_ other: WeightQuad, of quad: WeightQuad, level: Int) -> Bool {
        for l in 1..<level {
            if other.weight(atLevel: l) != quad.weight(atLevel: l) { return false }
        }
        return true
    }

    /// Look up the collation elements for a code point sequence (NFD),
    /// using the working table.
    func lookup(_ scalars: [UInt32]) -> [WeightQuad] {
        let key = nfd(scalars)
        // Longest contraction match first.
        for length in stride(from: min(3, key.count), through: 2, by: -1) {
            guard key.count >= length else { continue }
            let prefixKey = Array(key.prefix(length))
            if let group = contractions[key[0]], let quads = group[prefixKey] {
                return quads
            }
        }
        if key.count == 1, let quads = singles[key[0]] {
            return quads
        }
        // A multi-code-point reset string that is not a contraction is
        // the concatenation of its code points' elements (UTS #10
        // section 7.2): look each code point up individually.
        if key.count > 1 {
            var result: [WeightQuad] = []
            var i = 0
            while i < key.count {
                if let group = contractions[key[i]] {
                    // Try a contraction starting here.
                    var matched = false
                    for length in stride(from: min(3, key.count - i), through: 2, by: -1) {
                        let sub = Array(key[i..<(i + length)])
                        if let quads = group[sub] {
                            result.append(contentsOf: quads)
                            i += length
                            matched = true
                            break
                        }
                    }
                    if matched { continue }
                }
                if let quads = singles[key[i]] {
                    result.append(contentsOf: quads)
                } else if let range = DUCETLookup.implicitRange(for: key[i]) {
                    // Implicit-weight code point: the AAAA/BBBB pair.
                    let aaaa: UInt16
                    let bbbb: UInt16
                    switch range.kind {
                    case 1:
                        aaaa = 0xFB40 + UInt16(key[i] >> 15)
                        bbbb = UInt16((key[i] & 0x7FFF) | 0x8000)
                    case 2:
                        aaaa = 0xFB80 + UInt16(key[i] >> 15)
                        bbbb = UInt16((key[i] & 0x7FFF) | 0x8000)
                    default:
                        aaaa = range.weight
                        bbbb = UInt16((key[i] - range.base) | 0x8000)
                    }
                    result.append(WeightQuad(aaaa, 0x0020, 0x0002))
                    result.append(WeightQuad(bbbb, 0, 0))
                }
                i += 1
            }
            return result
        }
        return []
    }

    /// Assign collation elements to a code point sequence.
    private mutating func assign(_ scalars: [UInt32], to quads: [WeightQuad],
                                 prefix: [UInt32] = [], expansion: [UInt32] = [],
                                 identitySource: [UInt32]? = nil) {
        let key = nfd(scalars)
        guard !key.isEmpty else { return }
        // An expansion appends the extension's own (unmodified) elements.
        var finalQuads = quads
        if !expansion.isEmpty {
            let extKey = nfd(expansion)
            let extQuads = lookup(extKey)
            finalQuads.append(contentsOf: extQuads)
        }
        if !prefix.isEmpty {
            prefixes[key] = (prefix: nfd(prefix), quads: finalQuads)
            return
        }
        // Record the identity source for the identical level (UTS #35
        // part 5, "Tailored Strings"): a key mapped with `=` to another
        // key's elements collates identically to it.
        if let identitySource = identitySource {
            let source = nfd(identitySource)
            if source != key {
                identitySources[key] = source
            }
        }
        if key.count == 1 {
            singles[key[0]] = finalQuads
        } else {
            contractions[key[0], default: [:]][key] = finalQuads
        }
        // Maintain the used-primary set as the working table changes
        // (`[before N]` placement reads it). The sorted level indexes are
        // built once lazily for the clamp and are not updated per assign:
        // updating them made the large starred-range locales (ja/standard,
        // ko/standard) O(n^2).
        for q in finalQuads where q.primary != 0 { usedPrimaries.insert(q.primary) }
    }

    /// The collation elements of a string under this tailoring, for the
    /// sort-key builder. The input is normalized to NFD first (UTS #10
    /// section 7.1), then matched against the working table with the
    /// longest-match rule; code points with no entry fall back to the
    /// root collation's implicit weights.
    public func collationElements(_ string: String) -> [CollationElement] {
        let nfd = UnicodeNormalization.normalize(string, to: .nfd)
        let scalars = nfd.unicodeScalars.map { UInt32($0.value) }
        var elements: [CollationElement] = []
        // Positions consumed by a discontiguous contraction's later key
        // members (UTS #10 section 7.2, S2.1): the skipped non-starters
        // between them are matched on their own as the scan continues.
        var consumed = Set<Int>()
        var i = 0
        while i < scalars.count {
            if consumed.contains(i) {
                i += 1
                continue
            }
            // A prefix (context-before) mapping matches first (UTS #35
            // part 5, "Context-Sensitive Mappings"): the relation string
            // is mapped when the text already consumed before this
            // position ends with the rule's prefix. Longest relation-key
            // match wins; the prefix is matched against the consumed text.
            if let (quads, length) = matchPrefix(scalars, at: i) {
                for q in quads {
                    elements.append(CollationElement(primary: q.primary,
                                                     secondary: q.secondary,
                                                     tertiary: q.tertiary,
                                                     quaternary: q.quaternary,
                                                     isVariable: false,
                                                     scalars: Array(scalars[i..<(i + length)])))
                }
                i += length
                continue
            }
            // Longest contraction match first, contiguous then
            // discontiguous (UTS #10 section 7.2, S2.1). A match must
            // not reuse a code point an earlier match already consumed
            // (block 211: the second macron must not contract with the
            // dot above the first match already took).
            if let match = longestTailoredContraction(scalars, from: i, consumed: consumed) {
                let identity = identitySources[match.key] ?? match.key
                for q in match.quads {
                    elements.append(CollationElement(primary: q.primary,
                                                     secondary: q.secondary,
                                                     tertiary: q.tertiary,
                                                     quaternary: q.quaternary,
                                                     isVariable: false,
                                                     scalars: identity))
                }
                // A discontiguous match consumes the key's members but
                // not the non-starters skipped between them; those are
                // matched on their own as the scan continues.
                consumed.formUnion(match.consumed)
                i += 1
                continue
            }
            if let quads = singles[scalars[i]] {
                // A tailored key collates identically to its identity
                // source (UTS #35 part 5, "Tailored Strings"): emit the
                // source's code points so the identical level matches.
                let identity = identitySources[Array(scalars[i..<(i + 1)])] ?? [scalars[i]]
                for q in quads {
                    elements.append(CollationElement(primary: q.primary,
                                                     secondary: q.secondary,
                                                     tertiary: q.tertiary,
                                                     quaternary: q.quaternary,
                                                     isVariable: false,
                                                     scalars: identity))
                }
                i += 1
                continue
            }
            // No tailored entry: fall back to the root collation. Look
            // the scalar up directly (it is already NFD, so no further
            // normalization is needed) instead of calling the root's
            // string-level collationElements, which re-normalizes.
            elements.append(contentsOf: rootElements(forScalar: scalars[i], source: source))
            i += 1
        }
        return elements
    }

    /// A tailored contraction match: the matched key, its elements, and
    /// the input positions of the key's members after the first (the
    /// first member sits at the scan position). A contiguous match
    /// consumes every member; a discontiguous match consumes only the
    /// members, leaving the skipped non-starters to be matched on their
    /// own.
    private struct ContractionMatch {
        let key: [UInt32]
        let quads: [WeightQuad]
        let consumed: [Int]
        /// The position past the last consumed code point.
        let reach: Int
    }

    /// The longest tailored contraction at `start`, contiguous and
    /// discontiguous over unblocked non-starters (UTS #10 section 7.2,
    /// S2.1). A discontiguous match is only taken when the contiguous
    /// prefix before the first skip is itself a match — a tailored
    /// single or a contraction in the table — the "partial-match
    /// backout" rule that keeps `dz`+acute from matching discontiguously
    /// when `dz` is not a contraction (block 153) while `a`+ring still
    /// matches over a skipped cedilla (block 195). The longest reach
    /// wins; the loop tries longer keys first, so equal reaches keep the
    /// longer key.
    private func longestTailoredContraction(_ scalars: [UInt32], from start: Int,
                                            consumed: Set<Int>) -> ContractionMatch? {
        guard let byKey = contractions[scalars[start]] else { return nil }
        let maxLength = min(8, byKey.keys.reduce(0) { max($0, $1.count) })
        var best: ContractionMatch?
        func better(_ a: ContractionMatch, than b: ContractionMatch) -> Bool {
            a.reach > b.reach
        }
        for length in stride(from: maxLength, through: 2, by: -1) {
            // Contiguous match. A member that an earlier match already
            // consumed disqualifies the whole key (block 211).
            if start + length <= scalars.count {
                var membersClash = false
                for p in (start + 1)..<(start + length) where consumed.contains(p) {
                    membersClash = true
                    break
                }
                if !membersClash {
                    let key = Array(scalars[start..<(start + length)])
                    if let quads = byKey[key] {
                        let m = ContractionMatch(key: key, quads: quads,
                                                 consumed: Array((start + 1)..<(start + length)),
                                                 reach: start + length)
                        if best == nil || better(m, than: best!) { best = m }
                    }
                }
            }
            // Discontiguous match over unblocked non-starters.
            if let m = discontiguousTailoredMatch(byKey, scalars: scalars, start: start,
                                                  length: length, consumedBefore: consumed) {
                if best == nil || better(m, than: best!) { best = m }
            }
        }
        return best
    }

    /// Match a contraction key of `length` members against `scalars`
    /// starting at `start`, skipping unblocked non-starters between
    /// members (UTS #10 section 7.2, S2.1.1 to S2.1.3). The contiguous
    /// prefix before the first skip must be a valid match (a tailored
    /// single or a contraction); otherwise the discontiguous match is
    /// refused (the partial-match backout rule). Keys are iterated in
    /// sorted order so the match is deterministic regardless of Swift's
    /// per-process dictionary seed.
    private func discontiguousTailoredMatch(_ byKey: [[UInt32]: [WeightQuad]],
                                            scalars: [UInt32],
                                            start: Int,
                                            length: Int,
                                            consumedBefore: Set<Int>) -> ContractionMatch? {
        for key in byKey.keys.filter({ $0.count == length }).sorted(by: { a, b in
            var i = 0
            while i < a.count && i < b.count {
                if a[i] != b[i] { return a[i] < b[i] }
                i += 1
            }
            return a.count < b.count
        }) {
            let quads = byKey[key]!
            var i = start + 1 // key[0] already matched at scalars[start]
            var member = 1
            var matchConsumed: [Int] = []
            var skipped = false
            var prefixValid = true
            var failed = false
            while member < key.count && i < scalars.count {
                // A key member must not match a code point an earlier
                // match already consumed (block 211).
                if consumedBefore.contains(i) { failed = true; break }
                if scalars[i] == key[member] {
                    if skipped && !prefixValid { failed = true; break }
                    matchConsumed.append(i)
                    member += 1
                    i += 1
                } else {
                    let cccC2 = canonicalCombiningClass(key[member])
                    let cccB = canonicalCombiningClass(scalars[i])
                    // D34/D35: only an unblocked non-starter (ccc(B) > 0
                    // and ccc(B) < ccc(C2)) may be skipped.
                    guard cccB > 0 && cccB < cccC2 else { failed = true; break }
                    if !skipped {
                        skipped = true
                        // Partial-match backout: a discontiguous match
                        // is allowed only when the contiguous prefix
                        // before the first skip is itself a match — a
                        // tailored single or a contraction. `a`+ring
                        // skips a cedilla because `[a]` is a match (block
                        // 195); `dz`+acute backs out because `[d,z]` is
                        // not a contraction (block 153).
                        prefixValid = isContiguousMatch(scalars, start: start, end: i)
                    }
                    i += 1
                }
            }
            if !failed && member == key.count {
                return ContractionMatch(key: key, quads: quads, consumed: matchConsumed,
                                        reach: (matchConsumed.max() ?? start) + 1)
            }
        }
        return nil
    }

    /// Whether the contiguous text `scalars[start..<end]` is itself a
    /// match: a single tailored code point, or a contraction in the
    /// working table. Used to gate discontiguous matches (the
    /// partial-match backout rule).
    private func isContiguousMatch(_ scalars: [UInt32], start: Int, end: Int) -> Bool {
        let key = Array(scalars[start..<end])
        if key.count == 1 {
            return singles[key[0]] != nil
        }
        return contractions[key[0]]?[key] != nil
    }

    /// Match a prefix (context-before) mapping at `i`: the longest
    /// relation key in the `prefixes` table that matches `scalars[i...]`
    /// AND whose prefix matches the end of the text already consumed
    /// (`scalars[0..<i]`). Returns the mapped elements and the relation
    /// key's length, or nil when no prefix rule applies. UTS #35 part 5,
    /// "Context-Sensitive Mappings": the prefix matches only already-
    /// consumed text, and longest match wins.
    private func matchPrefix(_ scalars: [UInt32], at i: Int) -> ([WeightQuad], Int)? {
        var best: ([WeightQuad], Int)?
        var bestKeyLength = 0
        for (key, entry) in prefixes {
            let keyLength = key.count
            guard keyLength >= 1, i + keyLength <= scalars.count else { continue }
            // The relation key must match at i.
            guard Array(scalars[i..<(i + keyLength)]) == key else { continue }
            // The prefix must match the end of the consumed text.
            let prefix = entry.prefix
            guard !prefix.isEmpty else { continue }
            let contextStart = i - prefix.count
            guard contextStart >= 0 else { continue }
            guard Array(scalars[contextStart..<i]) == prefix else { continue }
            // Longest relation-key match wins.
            if keyLength > bestKeyLength {
                best = (entry.quads, keyLength)
                bestKeyLength = keyLength
            }
        }
        return best
    }

    /// The root collation's elements for a single already-NFD scalar: its
    /// DUCET entry, or its implicit-weight pair, or the unassigned pair.
    /// This avoids the string-level normalization for the tailoring's
    /// per-scalar root fallback.
    private func rootElements(forScalar scalar: UInt32, source: CollationSource) -> [CollationElement] {
        if let entry = DUCETLookup.entry(for: scalar, source: source) {
            return entry.weights.map {
                CollationElement(primary: $0.primary, secondary: $0.secondary,
                                 tertiary: $0.tertiary, isVariable: $0.isVariable,
                                 scalars: [scalar])
            }
        }
        if let range = DUCETLookup.implicitRange(for: scalar) {
            let aaaa: UInt16
            let bbbb: UInt16
            switch range.kind {
            case 1:
                aaaa = 0xFB40 + UInt16(scalar >> 15)
                bbbb = UInt16((scalar & 0x7FFF) | 0x8000)
            case 2:
                aaaa = 0xFB80 + UInt16(scalar >> 15)
                bbbb = UInt16((scalar & 0x7FFF) | 0x8000)
            default:
                aaaa = range.weight
                bbbb = UInt16((scalar - range.base) | 0x8000)
            }
            return [
                CollationElement(primary: aaaa, secondary: 0x0020, tertiary: 0x0002,
                                 isVariable: false, scalars: [scalar]),
                CollationElement(primary: bbbb, secondary: 0, tertiary: 0,
                                 isVariable: false, scalars: [scalar]),
            ]
        }
        // Unassigned (UTS #10 section 10.1.2, Table 16): AAAA =
        // 0xFBC0 + (CP >> 15), BBBB = (CP & 0x7FFF) | 0x8000.
        return [
            CollationElement(primary: 0xFBC0 + UInt16(scalar >> 15), secondary: 0x0020,
                             tertiary: 0x0002, isVariable: false, scalars: [scalar]),
            CollationElement(primary: UInt16((scalar & 0x7FFF) | 0x8000), secondary: 0,
                             tertiary: 0, isVariable: false, scalars: [scalar]),
        ]
    }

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