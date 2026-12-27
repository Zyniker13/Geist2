/// The tailoring builder's rule application: applying each LDML rule
/// chain to the working table (UTS #35 part 5, "Collation Tailorings"),
/// the reset position's elements honouring `[before N]` and the
/// logical-position commands, the working-table lookup, and the assign
/// step. Split out of `TailoredCollator` so each source file stays under
/// 400 lines (ROADMAP M10 step 6).

import UnicodeNormalization

extension TailoredCollator {
    /// NFD-normalize a code point sequence (canonical closure).
    static func nfd(_ scalars: [UInt32]) -> [UInt32] {
        var string = String()
        for scalar in scalars {
            if let s = Unicode.Scalar(scalar) { string.unicodeScalars.append(s) }
        }
        let nfd = UnicodeNormalization.normalize(string, to: .nfd)
        return nfd.unicodeScalars.map { $0.value }
    }

    /// NFD-normalize this instance's code point sequence.
    func nfd(_ scalars: [UInt32]) -> [UInt32] {
        Self.nfd(scalars)
    }

    /// Apply one rule chain to the working table.
    mutating func apply(_ chain: TailoringChain) {
        // The chain's logical-position command, if any, so a following
        // chain using the same position builds on this result.
        var chainLogicalPosition: (first: Bool, level: Int)?
        for command in chain.commands {
            if let lp = parseLogicalPosition(command) { chainLogicalPosition = lp }
        }
        // Reset the collision-scan gate for this chain; the insert-between
        // exception (in resetElements) or the plain same-reset default
        // below may enable it. Must run BEFORE resetElements, which sets
        // the gate when the exception fires.
        collisionScanEnabled = false
        // A chain that does not place a `[before N]` reset must not leave
        // a stale reserved-slot record for a stacked chain to consume
        // (decision 0002): clear it before resetElements, which sets it
        // when the chain's own placement reserves a slot.
        reservedPlacement = nil
        // The reset position maps to the current collation elements.
        var current = resetElements(chain)
        // Remember this chain's reserved slot under its reset key so a
        // stacked chain running after an unrelated chain still finds the
        // position it must extend (decision 0002). A list per key so a
        // reset placed at several levels keeps one position per
        // placement.
        if let rp = reservedPlacement, !chain.reset.isEmpty {
            reservedSlots[nfd(chain.reset), default: []].append(rp)
        }
        // The current chain's reset key (NFD), for the clamp's chained-rule
        // collision check (fires only when the chain resets a key an
        // earlier chain assigned as a relation).
        currentChainReset = nfd(chain.reset)
        // The insert-between exception (in resetElements) enables the
        // collision scan when it fires (the plain chain builds on the
        // reset's looked-up position). No plain-same-reset default: the
        // scan is O(table), so it fires only for the rare chains that
        // actually need it (blocks 1926/1948/1997), staying off the
        // dense-locale hot path.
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
        // Remember the LAST RELATION's elements (not the chain's reset).
        // The clamp reads them to know the relation's slot is taken, so an
        // increment onto it renumbers instead of colliding (the chained-rule
        // blocks 1917/1948: `& a < b < c < d& c < m` places `m` after `c`'s
        // tailored position, where `d` already sits). Also record every
        // relation key assigned, so the clamp's collision check fires only
        // when a later chain RESETS one of these keys (a chain building on
        // a previous chain's relation), not on the dense-locale hot path.
        for relation in chain.relations where !relation.relation.isEmpty {
            relationKeysAssigned.insert(nfd(relation.relation))
        }
        if let quad = lastAssigned, let lastRel = chain.relations.last,
           !lastRel.relation.isEmpty {
            lastRelationElements = quad
        }
    }

    /// The reset position's collation elements, honouring `[before N]`
    /// and the logical-position commands.
    mutating func resetElements(_ chain: TailoringChain) -> [WeightQuad] {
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
        // (the chained-rule blocks 1917, 1948).
        if let last = lastRelation, last.key == chain.reset {
            // The stacked result is returned as-is: re-placing it below
            // the reset string would move the second relation above the
            // first (blocks 442/462/482/492). The `[before N]` placement
            // below applies only to the first chain on a reset key.
            //
            // EXCEPTION (the chained-rule insert-between blocks
            // 1926/1948/1997): a PLAIN chain (no `[before N]`) that
            // resets the same key as the previous chain's RESET (not one
            // of its relations) must increment from the RESET's own
            // position, not the previous chain's final elements — `& a <
            // b < c < d& a < m` places `m` between `a` and `b`, not after
            // `d`. Build on the reset's looked-up position instead.
            var chainHasBefore = false
            for command in chain.commands where command.hasPrefix("before ") {
                chainHasBefore = true
            }
            if !chainHasBefore && last.key == chain.reset {
                let looked = lookup(chain.reset)
                if !looked.isEmpty {
                    // The insert-between exception fired: this plain chain
                    // builds on the RESET's looked-up position, so its
                    // increment can collide with an earlier chain's
                    // relation. Enable the clamp's collision scan for this
                    // chain only (rarer than "plain same-reset chain", so
                    // the O(table) scan stays off the dense-locale hot
                    // path — locale tailorings with plain same-reset chains
                    // but no insert-between exception do not enable it).
                    collisionScanEnabled = true
                    return looked
                }
            }
            return last.elements
        }
        guard let level = beforeLevel else { return elements }
        return placeBefore(elements, level: level)
    }

    /// Place a reset's elements before the reset string at level N (UTS
    /// #35 part 5, "Tailoring Before a Root Position"): the reset's weight
    /// at level N moves to a free slot below the reset string's, so a
    /// following `<`/`<<`/`<<<` relation at that strength lands between
    /// the reset and the reset string rather than on it. `[before 1]` and
    /// `[before 3]` move the primary (the common case the root positions
    /// rely on). `[before 2]` moves the secondary AND the primary below
    /// the reset string's: the reset string's common secondary is the
    /// minimum, so the secondary alone has no slot under it, and the
    /// primary must stay below the reset string's so the relation (which
    /// increments the secondary) does not lift the reset above the reset
    /// string at the primary level (block 462).
    mutating func placeBefore(_ elements: [WeightQuad], level: Int) -> [WeightQuad] {
        var index = elements.count - 1
        while index >= 0 && elements[index].strength < 1 { index -= 1 }
        guard index >= 0 else { return elements }
        var quad = elements[index]
        if level == 2 && quad.primary == 0 {
            // The reset string's last element is an implicit BBBB
            // element (primary 0, secondary weight): there is no
            // primary to lower, so move just the secondary to a free
            // slot below the reset string's own secondary. The relation
            // (which increments the secondary) then lands below the
            // reset string at the secondary level (block 452: ſ keeps
            // its root secondary 288, p and q go below it).
            guard let secTarget = freeWeightBelow(quad.secondary, level: 2) else {
                return elements
            }
            quad.secondary = secTarget
            var result = Array(elements[0...index])
            result[result.count - 1] = quad
            return result
        }
        guard quad.primary > 0 else { return elements }
        if level == 2 {
            // `[before 2]`: lower the secondary AND the primary below the
            // reset string's. Redesign (the dense-weight pattern proven
            // for `[before 1]`): use a NEAR free slot for each level when
            // one exists; otherwise RENUMBER that level to open a slot.
            // The relation (which increments the secondary) then lands
            // between the moved reset and the reset string at the
            // secondary level.
            let resetPrimary = quad.primary
            let resetSecondary = quad.secondary
            let secTarget: UInt16
            // When the slot directly below the reset string is used (a
            // tailored neighbour's common secondary, ICU ticket 10108
            // blocks 2257-2281), the nearby pair below the reset string
            // can sit BELOW that neighbour (block 2257: w's common
            // secondary S32 directly below x's S33, so the free pair is
            // 30/31), putting the relation below the neighbour instead of
            // between it and the reset string. Renumber the reset string's
            // own secondary up ONCE and place the moved reset at its old
            // slot: the relation's increment then takes the slot just
            // below the shifted reset string, above the neighbour. The
            // reset string's PRIMARY stays put (the nearby pair moved it
            // below the neighbour's primary in the old code, which is why
            // `w < y` failed at primary strength); the renumbered
            // secondary keeps the reset string above its own neighbour.
            if usedSecondaries.contains(resetSecondary &- 1) {
                // Open TWO slots under the reset string: renumber its
                // secondary up twice so the reset string sits two up and
                // the two slots below it are free. The moved reset takes
                // the lower slot and the relation's increment takes the
                // one just below the reset string. The reset string's
                // PRIMARY stays put (the nearby pair moved it below the
                // neighbour's primary in the old code, which is why
                // `w < y` failed at primary strength); the renumbered
                // secondary keeps the reset string above its own
                // neighbour. (Block 2257: w at S32 directly below x's
                // S33; block 2265: a at S32 directly below x's S33.)
                renumberAbove(resetSecondary, level: 2)
                renumberAbove(resetSecondary &+ 1, level: 2)
                secTarget = resetSecondary
                quad.primary = resetPrimary
                quad.secondary = secTarget
                var result = Array(elements[0...index])
                result[result.count - 1] = quad
                return result
            }
            if let near = nearbyFreeSecondaryBelow(resetSecondary) {
                // Reserve the near slot so a following stacked chain on
                // the same reset key cannot place into it (decision 0002,
                // step 3, the level-2 mirror of the primary near path).
                // The reset lands exactly here, so marking it taken is
                // honest; the next reservation lands one slot lower.
                _ = reservePosition(level: 2, below: near &+ 1)
                reservedPlacement = (level: 2, slot: near)
                secTarget = near
            } else {
                // The window below the reset is dense. Open TWO free slots
                // under the reset string: renumber its secondary up (freeing
                // its old slot), then renumber once more so the reset string
                // sits two up and the slots below it are free. The reset
                // takes the lower slot and the relation's increment takes
                // the one above — the slot one below the reset string may
                // be taken by a tailored neighbour's common secondary
                // (ICU ticket 10108 blocks 2257-2281), and a single freed
                // slot leaves the increment colliding with the reset string
                // (blocks 1917/1936).
                renumberAbove(resetSecondary, level: 2)
                renumberAbove(resetSecondary &+ 1, level: 2)
                secTarget = resetSecondary
            }
            let priTarget: UInt16
            if let near = nearbyFreePrimaryBelow(resetPrimary) {
                priTarget = near
            } else {
                // Two freed slots, as above: the reset takes the lower and
                // the relation's increment the upper one.
                renumberAbove(resetPrimary, level: 1)
                renumberAbove(resetPrimary &+ 1, level: 1)
                priTarget = resetPrimary
            }
            quad.primary = priTarget
            quad.secondary = secTarget
            var result = Array(elements[0...index])
            result[result.count - 1] = quad
            return result
        }
        // `[before 1]` / `[before 3]`: move the primary.
        // Redesign: when a free primary slot exists NEAR the reset
        // string (within a small window below it), use it; otherwise the
        // weight space is dense and RENUMBERING opens a slot — shift
        // every working-table element whose primary is at or above the
        // reset string's primary up by one, so the reset moves to
        // (resetPrimary - 1) and the following relation lands between
        // them. Renumbering preserves every existing ordering (the
        // shifted elements move up together) and is ICU's approach to
        // inserting into a dense weight space.
        let resetPrimary = quad.primary
        if let near = nearbyFreePrimaryBelow(resetPrimary) {
            // Reserve the near slot so a following stacked chain on the
            // same reset key cannot place into it (decision 0002, step 3).
            // The reset lands exactly here, so marking it taken is honest;
            // the next reservation lands one slot lower. The dense path
            // below does NOT reserve: there the reset's slot is
            // `resetPrimary` itself and the relation increments above it,
            // and reserving would block legitimate placements.
            _ = reservePosition(level: 1, below: near &+ 1)
            reservedPlacement = (level: 1, slot: near)
            quad.primary = near
            var result = Array(elements[0...index])
            result[result.count - 1] = quad
            return result
        }
        // The window below the reset is dense. Open TWO free slots under
        // the reset string (renumber twice): the reset takes the lower and
        // the relation's increment the upper one. A single freed slot
        // leaves the increment colliding with the reset string (blocks
        // 1917/1936), and the slot one below the reset string may be taken
        // by a tailored neighbour's common primary (ICU ticket 10108
        // blocks 2257-2281).
        renumberAbove(resetPrimary, level: 1)
        renumberAbove(resetPrimary &+ 1, level: 1)
        quad.primary = resetPrimary
        var result = Array(elements[0...index])
        result[result.count - 1] = quad
        return result
    }

    /// The largest used primary weight strictly below `w` that leaves a
    /// gap of at least two integers (so a following increment lands
    /// between the moved reset and the reset string), searching only a
    /// small window below `w`. Returns nil when the window is dense,
    /// which signals the caller to renumber instead (the dense-weight
    /// redesign).
    func nearbyFreePrimaryBelow(_ w: UInt16, window: UInt16 = 64) -> UInt16? {
        guard w > 2 else { return nil }
        let lo = w > window ? w - window : 1
        var candidate = w - 1
        while candidate >= lo {
            if !usedPrimaries.contains(candidate)
                && !usedPrimaries.contains(candidate &+ 1) {
                return candidate
            }
            candidate -= 1
        }
        return nil
    }

    /// The largest used secondary weight strictly below `w` that leaves a
    /// gap of at least two integers (so a following `<<` increment lands
    /// between the moved reset and the reset string), searching only a
    /// small window below `w`. Returns nil when the window is dense,
    /// which signals the caller to renumber instead (the dense-weight
    /// redesign).
    func nearbyFreeSecondaryBelow(_ w: UInt16, window: UInt16 = 64) -> UInt16? {
        guard w > 2 else { return nil }
        let lo = w > window ? w - window : 1
        var candidate = w - 1
        while candidate >= lo {
            if !usedSecondaries.contains(candidate)
                && !usedSecondaries.contains(candidate &+ 1) {
                return candidate
            }
            candidate -= 1
        }
        return nil
    }

    /// Parse a `[first/last <level> ignorable]` logical-position command
    /// (UTS #35 part 5, "Specifying Logical Positions"). Returns the
    /// direction (first/last) and the level (1, 2, or 3), or nil.
    func parseLogicalPosition(_ command: String) -> (first: Bool, level: Int)? {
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
    func logicalBoundaryCE(first: Bool, level: Int) -> WeightQuad? {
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

    /// Look up the collation elements for a code point sequence (NFD),
    /// using the working table.
    func lookup(_ scalars: [UInt32]) -> [WeightQuad] {
        let key = nfd(scalars)
        // Longest contraction match first. A contraction whose key
        // contains a code point `[suppressContractions]` named is not
        // matched (UTS #35 part 5, "Suppressing Contractions"), so its
        // members sort individually.
        for length in stride(from: min(3, key.count), through: 2, by: -1) {
            guard key.count >= length else { continue }
            let prefixKey = Array(key.prefix(length))
            if suppressedCodePoints.isDisjoint(with: prefixKey),
               let group = contractions[key[0]], let quads = group[prefixKey] {
                return quads
            }
        }
        if key.count == 1, let quads = singles[key[0]] {
            return quads
        }
        // A multi-code-point reset string that is not a contraction is
        // the concatenation of its code points' elements (UTS #10
        // section 7.2): look each code point up individually. A prefix
        // (context-before) mapping applies WITHIN the reset string too
        // (UTS #35 part 5, "Context-Sensitive Mappings"): block 876
        // `&a=p|x &px=y` resolves the reset `px` with the `p|x`→a rule,
        // so `px` is p + a, not p + x.
        if key.count > 1 {
            var result: [WeightQuad] = []
            var i = 0
            while i < key.count {
                if let (quads, length) = matchPrefix(key, at: i) {
                    result.append(contentsOf: quads)
                    i += length
                    continue
                }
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
    mutating func assign(_ scalars: [UInt32], to quads: [WeightQuad],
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
        // Maintain the used-weight sets as the working table changes
        // (`[before N]` placement reads them). The sorted level indexes
        // are built once lazily for the clamp and are not updated per
        // assign: updating them made the large starred-range locales
        // (ja/standard, ko/standard) O(n^2).
        for q in finalQuads {
            if q.primary != 0 { usedPrimaries.insert(q.primary) }
            if q.secondary != 0 { usedSecondaries.insert(q.secondary) }
            if q.tertiary != 0 { usedTertiaries.insert(q.tertiary) }
        }
    }
}