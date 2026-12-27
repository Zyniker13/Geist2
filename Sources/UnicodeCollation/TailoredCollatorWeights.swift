/// The tailoring builder's weight allocation: the operator algorithm
/// (UTS #35 part 5, "Orderings"), the level indexes the clamp reads, and
/// the weight-availability helpers. Split out of `TailoredCollator` so
/// each source file stays under 400 lines (ROADMAP M10 step 6).

extension TailoredCollator {
    /// Compare two ignorable CEs from `level` upward (levels `level`...4),
    /// returning a `ComparisonResult`-style Int: negative when `a` sorts
    /// before `b`, 0 when equal, positive when after.
    func compareQuads(_ a: WeightQuad, _ b: WeightQuad, fromLevel level: Int) -> Int {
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
    func isIgnorableAtLevel(_ quad: WeightQuad, level: Int) -> Bool {
        guard quad.weight(atLevel: level) == 0 else { return false }
        for l in (level + 1)...4 where quad.weight(atLevel: l) != 0 { return true }
        return false
    }

    /// true when `primary` is already used as a primary weight by some
    /// element in the working table. O(1) via the used-primary set:
    /// `[before N]` placement asks this in a loop, and a full scan or a
    /// rebuilt index per call made the large tailorings take minutes.
    func isPrimaryTaken(_ primary: UInt16) -> Bool {
        usedPrimaries.contains(primary)
    }

    /// true when `weight` at `level` is already used by some element in
    /// the working table. `[before N]` placement asks this in a loop for
    /// the secondary and tertiary levels (the used-primary set does not
    /// cover them).
    func isWeightTakenGlobal(_ weight: UInt16, level: Int) -> Bool {
        switch level {
        case 1: return usedPrimaries.contains(weight)
        case 2: return usedSecondaries.contains(weight)
        case 3: return usedTertiaries.contains(weight)
        default: return false
        }
    }

    /// The largest weight below `w` at `level` that no element in the
    /// current working table uses, or nil when there is none (the weight
    /// is already the minimum). Scans the used-weight sets, which `assign`
    /// maintains per level, so it sees weights assigned during rule
    /// application (the lazily built level indexes are stale).
    func freeWeightBelow(_ w: UInt16, level: Int) -> UInt16? {
        guard w > 0 else { return nil }
        var candidate = w - 1
        while candidate > 0 {
            if !isWeightTakenGlobal(candidate, level: level) { return candidate }
            candidate -= 1
        }
        return nil
    }

    /// Reserve a weight slot strictly below `w` at `level` (decision 0002,
    /// step 3 — the per-level position allocator's primitive). Returns the
    /// largest weight below `w` that no element in the working table uses,
    /// and MARKS IT TAKEN so later placements see it reserved. Reservation,
    /// not a post-hoc search for a free integer, is what makes insertion
    /// into a dense weight space possible: the slot is claimed before any
    /// element is placed into it, so a following chain stacking on the same
    /// reset key cannot collide with it. Returns nil when no slot exists
    /// below `w` (the weight is already the minimum). Levels 1...3 only;
    /// `[before N]` places at those levels (UTS #35 part 5, "Tailoring
    /// Before a Root Position").
    mutating func reservePosition(level: Int, below w: UInt16) -> UInt16? {
        guard w > 0, (1...3).contains(level) else { return nil }
        var candidate = w &- 1
        while candidate > 0 {
            if !isWeightTakenGlobal(candidate, level: level) {
                switch level {
                case 1: usedPrimaries.insert(candidate)
                case 2: usedSecondaries.insert(candidate)
                case 3: usedTertiaries.insert(candidate)
                default: break
                }
                return candidate
            }
            candidate -= 1
        }
        return nil
    }

    /// The next free slot of the reserved position for `key`: the lowest
    /// recorded slot for that key minus one, which is where a stacked
    /// chain on the same reset key places (decision 0002: a stacked chain
    /// places into the next slot of the same reserved position). When
    /// `level` is given, only records at that level count (a stacked
    /// chain extending at a specific level must not pick a slot recorded
    /// at another level). Nil when the key has no matching recorded
    /// position, or no slot exists below it.
    func nextReservedSlot(for key: [UInt32], level: Int? = nil) -> UInt16? {
        guard let records = reservedSlots[key] else { return nil }
        let matching = level.map { l in records.filter { $0.level == l } } ?? records
        guard let lowest = matching.map(\.slot).min(),
              lowest > 1 else { return nil }
        return lowest &- 1
    }

    /// true when `weight` at `level` is already used by some element with
    /// the same combination of higher-level weights as `quad`.
    func isWeightTaken(_ weight: UInt16, level: Int, quad: WeightQuad) -> Bool {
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
    mutating func applyOperator(_ op: RelationOperator, to elements: [WeightQuad]) -> [WeightQuad] {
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
    mutating func increment(_ elements: [WeightQuad], level: Int) -> [WeightQuad] {
        // A quaternary-after operator increments the reset CE's own
        // quaternary (0 -> 1) and keeps its primary and other weights,
        // so the relation string sorts after the reset string at the
        // quaternary level and the reset string still compares at
        // primary/secondary/tertiary (block 426: `<4 q` after `&a=e<<<<q`
        // with a at P9349S32T2 must keep a < x at primary). The
        // strength-search below would not find a CE at level 4 (the
        // reset's quaternary is 0), so the level-4 case is handled
        // directly here.
        if level == 4 {
            var index = elements.count - 1
            while index >= 0 && elements[index].strength < 1 { index -= 1 }
            var quad: WeightQuad
            var result: [WeightQuad]
            if index >= 0 {
                quad = elements[index]
                result = Array(elements[0...index])
            } else {
                quad = WeightQuad(0, 0, 0)
                result = [quad]
            }
            let w = quad.quaternary
            quad.quaternary = w &+ 1
            clamp(&quad, level: 4)
            result[result.count - 1] = quad
            return result
        }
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
    /// exists (the weight space is dense and the incremented weight
    /// collides with an equal weight), RENUMBER: shift every
    /// working-table element whose weight at this level is at or above
    /// the collision point up by one, opening a slot for the tailored
    /// entry (the redesign: gaps between assigned sort weights, UTS #35
    /// part 5 "Orderings" — ICU renumbers the same way). Shifting up
    /// preserves every existing ordering. The collision test is the
    /// O(1) used-weight set, so the common no-collision path stays cheap
    /// for the large locale tailorings.
    mutating func clamp(_ quad: inout WeightQuad, level: Int) {
        let weight = quad.weight(atLevel: level)
        if let next = nextWeightAbove(quad, level: level), weight >= next {
            if next > weight {
                quad.setWeight(next - 1, atLevel: level)
            } else {
                // Collision in a dense window: renumber to make a slot.
                renumberAbove(weight, level: level)
            }
        } else if weight != 0
                    && currentChainReset.map({ relationKeysAssigned.contains($0) }) == true
                    && lastRelationElements?.contains(where: {
                        $0.weight(atLevel: level) == weight
                    }) == true {
            // The current chain RESETS a key an earlier chain assigned as
            // a relation, and the incremented weight equals the slot the
            // most recent relation occupies (the chained-rule blocks
            // 1917/1948: `& a < b < c < d& c < m` increments c's 9351 to
            // 9352, where d — the relation chain 1 last assigned — already
            // sits). The sorted level index is stale here (built lazily,
            // not updated per assign), so nextWeightAbove cannot see the
            // equal weight; comparing against the stored relation elements
            // is O(1) and current. The reset-key gate keeps the O(table)
            // renumber off the dense-locale hot path (those increments do
            // not reset a previous relation's key).
            renumberAbove(weight, level: level)
        } else if collisionScanEnabled && weight != 0
                    && isWeightTaken(weight, level: level, quad: quad) {
            // A plain chain that resets the PREVIOUS chain's RESET key
            // (the chained-rule insert-between blocks 1926/1948/1997: `&
            // a < b < c < d& a < m` increments a's 9349 to 9350, where b
            // — the earlier chain's first relation — already sits). The
            // sorted level index is stale here (built lazily, not updated
            // per assign), so nextWeightAbove cannot see the equal weight;
            // scan the working table for a same-combination occupant and
            // renumber. The scan is O(table) but gated to these rare
            // chains (collisionScanEnabled), so it stays off the
            // dense-locale hot path.
            renumberAbove(weight, level: level)
        }
    }

    /// Shift every working-table element whose weight at `level` is at or
    /// above `weight` up by one, opening a slot at `weight` (the
    /// renumbering redesign). Order-preserving: every shifted element
    /// moves up together, so their relative order and their order against
    /// elements below the shift are unchanged. The used-weight sets and
    /// the lazily built level indexes are updated/invalidated to match.
    mutating func renumberAbove(_ weight: UInt16, level: Int) {
        var shifted = false
        for (key, quads) in singles {
            var changed = false
            var newQuads = quads
            for i in newQuads.indices where newQuads[i].weight(atLevel: level) >= weight {
                let w = newQuads[i].weight(atLevel: level)
                newQuads[i].setWeight(w &+ 1, atLevel: level)
                changed = true
            }
            if changed {
                singles[key] = newQuads
                shifted = true
            }
        }
        for (start, group) in contractions {
            var newGroup = group
            var changed = false
            for (key, quads) in group {
                var newQuads = quads
                for i in newQuads.indices where newQuads[i].weight(atLevel: level) >= weight {
                    let w = newQuads[i].weight(atLevel: level)
                    newQuads[i].setWeight(w &+ 1, atLevel: level)
                    changed = true
                }
                if changed { newGroup[key] = newQuads }
            }
            if changed {
                contractions[start] = newGroup
                shifted = true
            }
        }
        guard shifted else { return }
        // Rebuild the used-weight sets for this level from the shifted
        // table (the sets must not keep the old weights).
        switch level {
        case 1:
            usedPrimaries = []
            for quads in singles.values { for q in quads where q.primary != 0 { usedPrimaries.insert(q.primary) } }
            for group in contractions.values {
                for quads in group.values { for q in quads where q.primary != 0 { usedPrimaries.insert(q.primary) } }
            }
        case 2:
            usedSecondaries = []
            for quads in singles.values { for q in quads where q.secondary != 0 { usedSecondaries.insert(q.secondary) } }
            for group in contractions.values {
                for quads in group.values { for q in quads where q.secondary != 0 { usedSecondaries.insert(q.secondary) } }
            }
        case 3:
            usedTertiaries = []
            for quads in singles.values { for q in quads where q.tertiary != 0 { usedTertiaries.insert(q.tertiary) } }
            for group in contractions.values {
                for quads in group.values { for q in quads where q.tertiary != 0 { usedTertiaries.insert(q.tertiary) } }
            }
        default:
            break
        }
        // The level indexes are stale after a renumber; rebuild lazily.
        level1Index = nil
        level2Index = nil
        level3Index = nil
        // The reserved-slot records may also be stale: a renumber shifts
        // weights at or above `weight`, so a recorded slot at or above
        // `weight` no longer refers to the same reserved position. Drop
        // the records at or above the shift point (decision 0002); a
        // later placement re-records them. Records strictly below the
        // shift point are untouched and stay.
        for (key, records) in reservedSlots {
            reservedSlots[key] = records.filter { $0.slot < weight }
        }
        reservedSlots = reservedSlots.filter { !$0.value.isEmpty }
    }

    /// Ensure the level indexes are built.
    mutating func buildIndexesIfNeeded() {
        if level1Index == nil { level1Index = buildLevelIndex(1) }
        if level2Index == nil { level2Index = buildLevelIndex(2) }
        if level3Index == nil { level3Index = buildLevelIndex(3) }
    }

    /// Build a sorted index of (key, weight) at `level` across the whole
    /// working table. Built once, on first clamp.
    func buildLevelIndex(_ level: Int) -> [KeyedQuad] {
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
    mutating func maxWeightAtLevel(_ level: Int) -> UInt16 {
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
    mutating func nextWeightAbove(_ quad: WeightQuad, level: Int) -> UInt16? {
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
    func sameHigherCombination(_ other: WeightQuad, of quad: WeightQuad, level: Int) -> Bool {
        for l in 1..<level {
            if other.weight(atLevel: l) != quad.weight(atLevel: l) { return false }
        }
        return true
    }
}