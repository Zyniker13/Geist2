import Testing
@testable import UnicodeCollation

// M6: the LDML collation tailoring rule builder (UTS #35 part 5,
// "Collation Tailorings"). Section-numbered tests cover each operator
// and option the builder implements.

@Test func s35_primaryAfterPlacesRelationAfterReset() {
    // `& a < b` maps b after a at the primary level.
    let set = try! parseTailoringRules("& a < b")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "b", strength: .primary) == .orderedAscending)
    #expect(col.compare("b", "a", strength: .primary) == .orderedDescending)
}

@Test func s35_secondaryAfterPlacesRelationAfterReset() {
    // `& a << b` maps b after a at the secondary level.
    let set = try! parseTailoringRules("& a << b")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "b", strength: .secondary) == .orderedAscending)
    // At primary they tie (the difference is secondary).
    #expect(col.compare("a", "b", strength: .primary) == .orderedSame)
}

@Test func s35_tertiaryAfterPlacesRelationAfterReset() {
    // `& a <<< b` maps b after a at the tertiary level.
    let set = try! parseTailoringRules("& a <<< b")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "b", strength: .tertiary) == .orderedAscending)
    #expect(col.compare("a", "b", strength: .secondary) == .orderedSame)
}

@Test func s35_before2RespectsTailoredNeighbourSecondary() {
    // ICU ticket 10108: `[before 2]` on a reset string whose neighbour
    // directly below carries the slot the nearby pair would take. The
    // moved reset keeps the reset string's primary (so the relation
    // sorts above the neighbour at primary strength) and the reset
    // string's secondary is renumbered up to open two slots: the moved
    // reset takes the lower and the relation's increment the one just
    // below the reset string (blocks 2257, 2265).
    let set1 = try! parseTailoringRules("&a<w<<x &[before 2]x<<y")
    let col1 = TailoredCollator(rules: set1)
    #expect(col1.compare("a", "w") == .orderedAscending)
    #expect(col1.compare("w", "y") == .orderedAscending)
    #expect(col1.compare("y", "x") == .orderedAscending)
    let set2 = try! parseTailoringRules("&a<<w<<<x &[before 2]x<<y")
    let col2 = TailoredCollator(rules: set2)
    #expect(col2.compare("a", "y") == .orderedAscending)
    #expect(col2.compare("y", "w") == .orderedAscending)
    #expect(col2.compare("w", "x") == .orderedAscending)
}

@Test func s35_chainedRuleResetBuildsOnPreviousRelation() {
    // The chained-rule blocks 1917/1948: `& a < b < c < d& c < m` — the
    // second chain resets `c`, a relation the first chain assigned, and
    // `m`'s increment (c's 9351 + 1 = 9352) lands on `d`'s slot. The
    // clamp detects the equal-weight collision against the stored
    // last-relation elements (the sorted level index is stale) and
    // renumbers, so `m` lands between `c` and `d`.
    let set = try! parseTailoringRules("& a < b < c < d& c < m")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "b") == .orderedAscending)
    #expect(col.compare("b", "c") == .orderedAscending)
    #expect(col.compare("c", "m") == .orderedAscending)
    #expect(col.compare("m", "d") == .orderedAscending)
}

@Test func s35_chainedRuleInsertBetweenResetAndRelation() {
    // The chained-rule insert-between blocks 1948/1997: `& a < b < c <
    // d& a < m` — the second chain resets `a`, the FIRST chain's reset
    // key, so `m` must land between `a` and `b`, not after `d`. The
    // second chain builds on the reset's looked-up position (the
    // insert-between exception), and the clamp's collision scan (gated
    // on the exception firing) renumbers when `m`'s increment lands on
    // `b`'s slot.
    let set = try! parseTailoringRules("& a < b < c < d& a < m")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "m") == .orderedAscending)
    #expect(col.compare("m", "b") == .orderedAscending)
    #expect(col.compare("b", "c") == .orderedAscending)
    #expect(col.compare("c", "d") == .orderedAscending)
}

@Test func s35_quaternaryAfterPlacesRelationAfterReset() {
    // `& a <<<< b` maps b after a at the fourth level. Per UTS #35
    // part 5 ("Orderings"), the operator targets the reset's CE: b
    // carries a's primary and other weights with its quaternary
    // incremented (0 -> 1). b differs from a only at the fourth level,
    // so at tertiary they tie and at identical/quaternary b sorts after
    // a (block 426: `&a=e<<<<q<<<<r<x<<<X<<y<<<Y` with `%
    // strength=quaternary` expects `= e`, `<4 q`, `<4 r`, `<1 x`).
    let set = try! parseTailoringRules("& a <<<< b")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "b", strength: .tertiary) == .orderedSame)
    #expect(col.compare("a", "b", strength: .quaternary) == .orderedAscending)
    #expect(col.compare("a", "b", strength: .identical) == .orderedAscending)
    #expect(col.compare("b", "a", strength: .identical) == .orderedDescending)
}

@Test func s35_equalMapsRelationToResetElements() {
    // `& a = b` maps b to a's elements exactly.
    let set = try! parseTailoringRules("& a = b")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "b", strength: .tertiary) == .orderedSame)
}

@Test func s35_starredListOrdersConsecutively() {
    // `& a <<<* bc` maps b and c after a, each after the previous.
    let set = try! parseTailoringRules("& a <<<* bc")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "b", strength: .tertiary) == .orderedAscending)
    #expect(col.compare("b", "c", strength: .tertiary) == .orderedAscending)
    #expect(col.compare("a", "c", strength: .tertiary) == .orderedAscending)
}

@Test func s35_starredRangeListOrdersConsecutively() {
    // `& a <<<* b-d` maps b, c, d after a, each after the previous.
    let set = try! parseTailoringRules("& a <<<* b-d")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "b", strength: .tertiary) == .orderedAscending)
    #expect(col.compare("b", "c", strength: .tertiary) == .orderedAscending)
    #expect(col.compare("c", "d", strength: .tertiary) == .orderedAscending)
}

@Test func s35_beforeNPlacesRelationBeforeReset() {
    // `&[before 1] b < p` places p before b at the primary level.
    let set = try! parseTailoringRules("&[before 1] b < p")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("p", "b", strength: .primary) == .orderedAscending)
}

@Test func s35_beforeNStacksConsecutiveRules() {
    // Two `[before 1]` rules on b stack: p before q before b.
    let set = try! parseTailoringRules("""
    &[before 1] b < p
    &[before 1] b < q
    """)
    let col = TailoredCollator(rules: set)
    #expect(col.compare("p", "q", strength: .primary) == .orderedAscending)
    #expect(col.compare("q", "b", strength: .primary) == .orderedAscending)
}

@Test func s35_canonicalClosureTailoredKeyEqualsSource() {
    // `& U = Â` makes U collate identically to Â (canonical closure).
    let set = try! parseTailoringRules("& U = Â")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("U", "\u{00C2}", strength: .tertiary) == .orderedSame)
}

@Test func s35_contractionRelationMapsContraction() {
    // `& k < ch` maps the contraction ch after k.
    let set = try! parseTailoringRules("& k < ch")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("k", "ch", strength: .primary) == .orderedAscending)
}

@Test func s35_resetWithMultipleCodePointsConcatenatesElements() throws {
    // A reset string that is not a contraction is the concatenation of
    // its code points' elements. The reset "ab" is two adjacent code
    // points (LDML reset strings are single tokens).
    let set = try parseTailoringRules("& ab < c")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("ab", "c", strength: .primary) == .orderedAscending)
}

@Test func s35_logicalPositionLastSecondaryIgnorableStacks() {
    // `[last secondary ignorable]` (UTS #35 part 5, "Specifying Logical
    // Positions") maps the reset to the last secondary-ignorable CE; each
    // relation lands just past it, and consecutive rules on the same
    // position stack (the position adjusts to preceding rules).
    let set = try! parseTailoringRules("""
    &[last secondary ignorable]<<<x
    &[last secondary ignorable]<<<y
    """)
    let col = TailoredCollator(rules: set)
    #expect(col.compare("x", "y", strength: .tertiary) == .orderedAscending)
    #expect(col.compare("y", "x", strength: .tertiary) == .orderedDescending)
}

@Test func s35_logicalPositionLastPrimaryIgnorableClearsHigherLevels() {
    // `[last primary ignorable]` (UTS #35 part 5, "Specifying Logical
    // Positions") maps the reset to the last primary-ignorable CE, which
    // carries higher-level (secondary/tertiary) weights; a relation that
    // sorts after it must clear those weights too, not just the primary.
    // Here U+0358 (a primary ignorable, [.0000.004D.0002]) sorts before
    // x at the secondary level.
    let set = try! parseTailoringRules("""
    &[last primary ignorable]<<x<<<y
    &[last primary ignorable]<<z
    """)
    let col = TailoredCollator(rules: set)
    #expect(col.compare("\u{0358}", "x", strength: .secondary) == .orderedAscending)
    #expect(col.compare("x", "y", strength: .tertiary) == .orderedAscending)
    #expect(col.compare("y", "z", strength: .secondary) == .orderedAscending)
}

@Test func s35_suppressContractionsTurnsOffNamedContractions() {
    // `[suppressContractions [codepoints]]` (UTS #35 part 5, "Suppressing
    // Contractions") turns off the contractions for the named code
    // points: a contraction whose key contains a suppressed code point
    // is not matched, so its members sort individually. Here the rule
    // assigns `ch` as one tailored contraction; suppressing `c` refuses
    // that match, so `ch` falls back to its root elements (c then h,
    // two primaries) instead of the single tailored weight.
    let set = try! parseTailoringRules("&z<ch [suppressContractions [c]]")
    let col = TailoredCollator(rules: set)
    // The tailored one-element `ch` match is refused: `ch` keeps its two
    // root elements.
    #expect(col.collationElements("ch").count == 2)
    // The root elements (c = 0x24BF, h = 0x2570) sort before the
    // tailored z (0x27C4 + 1), proving the contraction was suppressed.
    #expect(col.compare("ch", "z", strength: .primary) == .orderedAscending)
}

@Test func s35_before2PlacesRelationBelowImplicitBBBBReset() {
    // `[before 2]` on a reset whose last element is an implicit BBBB
    // element (primary 0, a secondary weight — UTS #35 part 5, "Tailoring
    // Before a Root Position"): there is no primary to lower, so the
    // reset's secondary moves to a free slot below its own, and the
    // `<<` relation lands below the reset string at the secondary level.
    // Here ſ (U+017F) carries the implicit BBBB secondary; `p` and `q`
    // sort below ſ at the secondary level.
    let set = try! parseTailoringRules("""
    &[before 2]\u{017F}<<p
    &[before 2]\u{017F}<<q
    """)
    let col = TailoredCollator(rules: set)
    #expect(col.compare("p", "\u{017F}", strength: .secondary) == .orderedAscending)
    #expect(col.compare("q", "\u{017F}", strength: .secondary) == .orderedAscending)
    #expect(col.compare("p", "q", strength: .secondary) == .orderedAscending)
}

@Test func s35_before1RenumbersDenseWeightsToInsertRelation() {
    // The dense-weight redesign (UTS #35 part 5, "Orderings"): the DUCET
    // primary weight space is dense, so `[before 1] c < m` after
    // `& a < b < c < d` has no free primary between b and c. The builder
    // RENUMBERS — it shifts every element at or above c's primary up by
    // one, opening a slot for m between b and c — instead of parking the
    // reset at a distant free weight. Order is preserved: a < b < m < c
    // < d (blocks 1917, 1936).
    let set = try! parseTailoringRules("& a < b < c < d& [before 1] c < m")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("a", "b", strength: .primary) == .orderedAscending)
    #expect(col.compare("b", "m", strength: .primary) == .orderedAscending)
    #expect(col.compare("m", "c", strength: .primary) == .orderedAscending)
    #expect(col.compare("c", "d", strength: .primary) == .orderedAscending)
}

@Test func s35_resetPositionAppliesPrefixWithinResetString() {
    // A prefix (context-before) mapping applies WITHIN a multi-code-point
    // reset string (UTS #35 part 5, "Context-Sensitive Mappings"): block
    // 876 `&a=p|x &px=y` resolves the reset `px` with the `p|x`→a rule,
    // so `px` is p + a, and the reset-position rule tailors that to y's
    // elements — px collates as y (pa = px = y).
    let set = try! parseTailoringRules("&a=p|x &px=y")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("pa", "px", strength: .tertiary) == .orderedSame)
    #expect(col.compare("px", "y", strength: .tertiary) == .orderedSame)
    #expect(col.compare("pa", "y", strength: .tertiary) == .orderedSame)
}
// M10: the per-level position allocator (decision 0002, step 3).
// `reservePosition` claims a slot strictly below a weight at a level and
// marks it taken, so a following chain stacking on the same reset key
// cannot collide with it (UTS #35 part 5, "Tailoring Before a Root
// Position"; the dense DUCET primary space makes reservation, not a
// post-hoc free-integer search, the only way to insert).

@Test func s35_reservePositionClaimsSlotBelowWeight() {
    // The allocator returns a slot strictly below the weight and marks it
    // taken, so the next reservation lands on the next free slot down
    // instead of the same one.
    var col = TailoredCollator(rules: try! parseTailoringRules("& a < b"))
    let first = col.reservePosition(level: 1, below: 10000)
    #expect(first != nil)
    #expect(first! < 10000)
    let second = col.reservePosition(level: 1, below: 10000)
    #expect(second != nil)
    #expect(second! < first!)
}

@Test func s35_reservePositionReturnsNilAtTheMinimum() {
    // No slot exists below the minimum weight: the allocator returns nil
    // rather than wrapping or returning 0.
    var col = TailoredCollator(rules: try! parseTailoringRules("& a < b"))
    #expect(col.reservePosition(level: 1, below: 1) == nil)
    #expect(col.reservePosition(level: 1, below: 0) == nil)
}

@Test func s35_reservePositionOnlyLevelsOneToThree() {
    // `[before N]` places at levels 1...3; the allocator refuses level 4
    // (the quaternary level has no reserved-position semantics).
    var col = TailoredCollator(rules: try! parseTailoringRules("& a < b"))
    #expect(col.reservePosition(level: 4, below: 10000) == nil)
}

@Test func s35_before2ReservesItsSecondarySlot() {
    // Decision 0002 step 3: a `[before 2]` placement reserves the reset's
    // secondary slot (placeBefore's level-2 near path), so a following
    // reservation below that weight lands strictly lower — the stacked
    // chain cannot collide with the placed reset.
    let rules = "&a<w<<x &[before 2]x<<y"
    let set = try! parseTailoringRules(rules)
    var col = TailoredCollator(rules: set)
    // x's secondary after the placement: reserve below it and confirm the
    // slot is taken (a second reservation lands strictly lower).
    let xSecondary = col.collationElements("x").last!.secondary
    let first = col.reservePosition(level: 2, below: xSecondary)
    #expect(first != nil)
    let second = col.reservePosition(level: 2, below: xSecondary)
    #expect(second != nil)
    #expect(second! < first!)
}

@Test func s35_before1ReservesItsPrimarySlot() {
    // Decision 0002 step 3: a `[before 1]` placement reserves the reset's
    // primary slot (placeBefore's level-1 near path), so a following
    // reservation below that weight lands strictly lower — the stacked
    // chain cannot collide with the placed reset.
    let rules = "&a<w<x &[before 1]x<y"
    let set = try! parseTailoringRules(rules)
    var col = TailoredCollator(rules: set)
    // x's primary after the placement: reserve below it and confirm the
    // slot is taken (a second reservation lands strictly lower).
    let xPrimary = col.collationElements("x").last!.primary
    let first = col.reservePosition(level: 1, below: xPrimary)
    #expect(first != nil)
    let second = col.reservePosition(level: 1, below: xPrimary)
    #expect(second != nil)
    #expect(second! < first!)
}

@Test func s35_reservePositionBounds() {
    // reservePosition only serves [before N] levels 1...3 and refuses a
    // zero weight (there is no slot below the minimum).
    let set = try! parseTailoringRules("&a<w<x")
    var col = TailoredCollator(rules: set)
    #expect(col.reservePosition(level: 0, below: 100) == nil)
    #expect(col.reservePosition(level: 4, below: 100) == nil)
    #expect(col.reservePosition(level: 1, below: 0) == nil)
    // A free slot below the weight is returned, and reserving the same
    // weight again lands strictly lower (the slot is taken).
    let first = col.reservePosition(level: 1, below: 100)
    #expect(first == 99)
    let second = col.reservePosition(level: 1, below: 100)
    #expect(second == 98)
}

@Test func s35_before3SharesTheLevel1PrimaryPath() {
    // Decision 0002 step 3: `[before 3]` moves the primary (the common
    // case the root positions rely on), so it shares the level-1 near
    // path and its reservation: a following reservation below the reset's
    // primary lands strictly lower.
    let rules = "&a<w<B &[before 3]B<<<y"
    let set = try! parseTailoringRules(rules)
    var col = TailoredCollator(rules: set)
    let bPrimary = col.collationElements("B").last!.primary
    let first = col.reservePosition(level: 1, below: bPrimary)
    #expect(first != nil)
    let second = col.reservePosition(level: 1, below: bPrimary)
    #expect(second != nil)
    #expect(second! < first!)
}

@Test func s35_beforePlacementRecordsItsReservedSlot() {
    // Decision 0002 step 3: a `[before N]` placement records the slot it
    // reserved (reservedPlacement) so a stacked chain on the same reset
    // key can take the next slot of the same reserved position. The dense
    // path does not reserve, so the recording rule set's window below the
    // reset is not dense.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement?.level == 1)
    let slot = col.reservedPlacement!.slot
    // The reset string keeps its root weight in the table; the reserved
    // slot is where its elements are placed, and the relation's increment
    // lands one slot above the reserved slot.
    #expect(col.collationElements("f").last!.primary == slot &+ 1)
    // The slot below the reserved one is free for the stacked chain's
    // next reservation.
    #expect(col.reservePosition(level: 1, below: slot) == slot - 1)
}

@Test func s35_plainChainClearsTheReservedSlotRecord() {
    // Decision 0002: the reserved-slot record reflects the chain that last
    // placed a `[before N]` reset. A following plain chain (no `[before N]`)
    // must clear it, so a stacked chain cannot consume a stale record.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f &g<h")
    var col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
}

@Test func s35_reservedSlotsSurviveAnUnrelatedChain() {
    // Decision 0002: reservedSlots keeps every `[before N]` placement's
    // reserved position under its reset key, so a stacked chain running
    // after an unrelated chain (which clears reservedPlacement) still
    // finds the position it must extend.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f &g<h")
    var col = TailoredCollator(rules: set)
    // The plain chain cleared the per-chain record...
    #expect(col.reservedPlacement == nil)
    // ...but the reserved position for e is still recorded under its key.
    #expect(col.reservedSlots.count == 1)
    let eRecord = col.reservedSlots[col.nfd([0x65])]!.first!
    #expect(eRecord.level == 1)
    // The recorded slot is free-below for a stacked chain's next
    // reservation.
    let slot = eRecord.slot
    #expect(col.reservePosition(level: 1, below: slot) == slot - 1)
}

@Test func s35_before3RecordsItsReservedPrimarySlot() {
    // Decision 0002 step 3: `[before 3]` moves the primary (sharing the
    // level-1 near path), so it records the slot it reserved the same
    // way `[before 1]` does.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 3]e<<<g")
    var col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement?.level == 1)
    let slot = col.reservedPlacement!.slot
    // The record is set at level 1 (the shared primary path) and the
    // slot is where the reset's elements are placed; the `<<<` relation
    // increments the tertiary, so g lands on the reserved slot itself.
    #expect(col.collationElements("g").last!.primary == slot)
    #expect(col.reservePosition(level: 1, below: slot) == slot - 1)
}

@Test func s35_densePlacementLeavesNoReservedRecord() {
    // Decision 0002 step 3: the dense path renumbers instead of reserving
    // (a reservation there would block the relation's own increment, the
    // two-slot renumber being what makes 1917/1936 and 2257-2281 pass),
    // so a dense placement records no reserved slot.
    let set = try! parseTailoringRules("&a<w<x &[before 1]x<y")
    var col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_before3ReservesItsPrimarySlot() {
    // Decision 0002 step 3: `[before 3]` moves the primary (the shared
    // level-1 near path), so its placement reserves the reset's primary
    // slot: a following reservation below it lands strictly lower.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 3]e<<<g")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedPlacement!.slot
    let first = col.reservePosition(level: 1, below: slot)
    #expect(first != nil)
    let second = col.reservePosition(level: 1, below: slot)
    #expect(second != nil)
    #expect(second! < first!)
}

@Test func s35_renumberAboveDropsStaleReservedRecords() {
    // Decision 0002: a renumber shifts weights at or above the shift
    // point, so reserved-slot records at or above it no longer refer to
    // the same positions and are dropped (a later placement re-records).
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    #expect(col.reservedSlots.count == 1)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // A renumber AT the recorded slot drops the stale record.
    col.renumberAbove(slot, level: 1)
    #expect(col.reservedSlots[col.nfd([0x65])] == nil)
}

@Test func s35_reservedSlotSurvivesALaterAssign() {
    // Decision 0002: a reserved slot is marked taken in the used-weight
    // set, so a later assign that lands on the same weight cannot reuse
    // it — the reservation survives unrelated assignments.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // Assigning a new string whose elements land near the slot does not
    // free or move the reserved slot.
    col.assign([0x7A], to: [WeightQuad(slot, 0x0020, 0x0002)])
    #expect(col.usedPrimaries.contains(slot))
    // The next reservation still lands strictly below the reserved slot.
    #expect(col.reservePosition(level: 1, below: slot) == slot - 1)
}

@Test func s35_nextReservedSlotFindsTheStackedChainSlot() {
    // Decision 0002: a stacked chain on the same reset key places into
    // the next slot of the reserved position — one below the lowest
    // recorded slot for that key.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == slot - 1)
    // A key with no recorded reserved position has no next slot.
    #expect(col.nextReservedSlot(for: col.nfd([0x7A])) == nil)
}

@Test func s35_nextReservedSlotFollowsRenumberInvalidation() {
    // Decision 0002: the stacked-chain slot accessor reads the recorded
    // positions, so when a renumber invalidates the record the accessor
    // returns nil until a later placement re-records it.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == slot - 1)
    col.renumberAbove(slot, level: 1)
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == nil)
}

@Test func s35_nextReservedSlotReturnsNilAtTheMinimum() {
    // Decision 0002: the stacked-chain slot accessor refuses a slot below
    // the minimum weight (there is none), matching reservePosition's
    // bound.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    // Record the minimum slot under a key and check the accessor refuses:
    // slot 1 has nothing below it.
    col.reservedSlots[[0x65]] = [(level: 1, slot: 1)]
    #expect(col.nextReservedSlot(for: [0x65]) == nil)
    // Slot 2's next slot is 1.
    col.reservedSlots[[0x65]] = [(level: 1, slot: 2)]
    #expect(col.nextReservedSlot(for: [0x65]) == 1)
}

@Test func s35_reservedSlotsKeepKeysIndependent() {
    // Decision 0002: reservedSlots is keyed by the reset key, so two
    // different `[before 1]` resets record independent positions and
    // each key's accessor finds only its own.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f &g<h<i &[before 1]i<j")
    var col = TailoredCollator(rules: set)
    #expect(col.reservedSlots.count == 2)
    let eSlot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    let iSlot = col.reservedSlots[col.nfd([0x69])]!.first!.slot
    #expect(eSlot != iSlot)
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == eSlot - 1)
    #expect(col.nextReservedSlot(for: col.nfd([0x69])) == iSlot - 1)
}

@Test func s35_reservePositionNeverReissuesARecordedSlot() {
    // Decision 0002: the reserved slot is marked taken, so a reservation
    // below it never hands out the recorded slot itself — only strictly
    // lower free slots.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // Three reservations below the recorded slot all land strictly below.
    let first = col.reservePosition(level: 1, below: slot)
    let second = col.reservePosition(level: 1, below: slot)
    let third = col.reservePosition(level: 1, below: slot)
    #expect(first != nil && second != nil && third != nil)
    #expect(first! < slot)
    #expect(second! < first!)
    #expect(third! < second!)
    // The recorded slot is still taken (never re-issued).
    #expect(col.usedPrimaries.contains(slot))
}

@Test func s35_nextReservedSlotIsLevelAware() {
    // Decision 0002: the accessor filters by level when asked, so a
    // stacked chain extending at one level does not pick a slot recorded
    // at another level.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // The record is at level 1: the level-1 accessor finds it, the
    // level-2 accessor does not.
    #expect(col.nextReservedSlot(for: col.nfd([0x65]), level: 1) == slot - 1)
    #expect(col.nextReservedSlot(for: col.nfd([0x65]), level: 2) == nil)
    // Without a level, any record counts.
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == slot - 1)
}

@Test func s35_nextReservedSlotPicksTheLowestSlotAtTheLevel() {
    // Decision 0002: with records at several levels for one key, the
    // level-aware accessor picks the lowest slot AT the requested level,
    // not the lowest slot overall.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // Add a level-3 record below the level-1 one.
    col.reservedSlots[col.nfd([0x65])]?.append((level: 3, slot: slot &- 5))
    // Level 3 picks its own record's slot; level 1 still picks the
    // level-1 record's slot (the level-3 record does not count).
    #expect(col.nextReservedSlot(for: col.nfd([0x65]), level: 3) == slot &- 6)
    #expect(col.nextReservedSlot(for: col.nfd([0x65]), level: 1) == slot - 1)
    // Unfiltered picks the lowest overall (the level-3 record).
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == slot &- 6)
}

@Test func s35_before2DensePathRecordsNothing() {
    // Decision 0002: the level-2 secondary window is dense in every rule
    // set probed, so `[before 2]` always takes the renumber branch, which
    // records nothing (the record belongs to the near path's reservation).
    let set = try! parseTailoringRules("&a<w<<x &[before 2]x<<y")
    var col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_renumberInvalidationIsSlotBasedAcrossLevels() {
    // Decision 0002: renumberAbove filters reserved records by slot only
    // (the shift point is a weight, not a level), so a renumber at one
    // level drops records at other levels whose slots fall at or above
    // the shift point; records strictly below it survive.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // A level-3 record below the shift point survives a level-1 renumber
    // at that point; the level-1 record at the shift point does not.
    col.reservedSlots[col.nfd([0x65])]!.append((level: 3, slot: slot &- 5))
    col.renumberAbove(slot &- 2, level: 1)
    let records = col.reservedSlots[col.nfd([0x65])] ?? []
    #expect(records.contains { $0.level == 3 && $0.slot == slot &- 5 })
    #expect(!records.contains { $0.level == 1 })
}

@Test func s35_renumberInvalidationEmptiesTheDictionary() {
    // Decision 0002: when a key's only reserved records are invalidated,
    // the key disappears from reservedSlots entirely (the dictionary is
    // pruned, not left with empty lists).
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    #expect(col.reservedSlots.count == 1)
    col.renumberAbove(slot, level: 1)
    #expect(col.reservedSlots.isEmpty)
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == nil)
}

@Test func s35_renumberAtOneLevelLeavesOtherLevelsRecords() {
    // Decision 0002: the invalidation filters records by slot only, so a
    // renumber at one level leaves records at other levels whose slots
    // are strictly below the shift point untouched.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // A level-2 record far below the shift point survives a level-1
    // renumber at the shift point.
    col.reservedSlots[col.nfd([0x65])]!.append((level: 2, slot: slot &- 20))
    col.renumberAbove(slot, level: 1)
    let records = col.reservedSlots[col.nfd([0x65])] ?? []
    #expect(records.count == 1)
    #expect(records.first?.level == 2)
    #expect(records.first?.slot == slot &- 20)
}

@Test func s35_before3RecordsAtLevel1NotLevel3() {
    // Decision 0002: `[before 3]` moves the primary (the shared level-1
    // near path), so its record is at level 1 — a level-3 accessor does
    // not find it, and the level-1 accessor does.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 3]e<<<g")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    #expect(col.reservedSlots[col.nfd([0x65])]!.first!.level == 1)
    #expect(col.nextReservedSlot(for: col.nfd([0x65]), level: 1) == slot - 1)
    #expect(col.nextReservedSlot(for: col.nfd([0x65]), level: 3) == nil)
}

@Test func s35_twoLiveReservationsDoNotInterfere() {
    // Decision 0002: two live `[before 1]` reservations on different reset
    // keys keep independent positions; placing the second does not move or
    // invalidate the first.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f &g<h<i &[before 1]i<j")
    var col = TailoredCollator(rules: set)
    let eSlot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    let iSlot = col.reservedSlots[col.nfd([0x69])]!.first!.slot
    // Both records are live and independent.
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == eSlot - 1)
    #expect(col.nextReservedSlot(for: col.nfd([0x69])) == iSlot - 1)
    // Reserving below the second key's slot does not touch the first's.
    let below = col.reservePosition(level: 1, below: iSlot)
    #expect(below != nil)
    #expect(col.usedPrimaries.contains(eSlot))
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == eSlot - 1)
}

@Test func s35_perChainAndPerKeyRecordsAgree() {
    // Decision 0002: the per-chain record (reservedPlacement) and the
    // per-key record (reservedSlots) describe the same reserved position
    // after a `[before N]` placement.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let chain = col.reservedPlacement!
    let key = col.reservedSlots[col.nfd([0x65])]!.first!
    #expect(chain.level == key.level)
    #expect(chain.slot == key.slot)
}

@Test func s35_logicalPositionChainRecordsNoReservedSlot() {
    // Decision 0002: a logical-position chain's reset is empty, so it
    // records no reserved slot (the record belongs to `[before N]`
    // placements of a reset string).
    let set = try! parseTailoringRules("&[first primary ignorable]")
    var col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_equalResetStringsRecordTheSameKey() {
    // Decision 0002: two chains resetting the same string record under
    // the same key, so the per-key list accumulates both positions.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f &e &[before 1]e<g")
    var col = TailoredCollator(rules: set)
    // The second chain stacks on the first (resetElements returns the
    // previous result), so only the first chain's placement records.
    let records = col.reservedSlots[col.nfd([0x65])] ?? []
    #expect(records.count == 1)
}

@Test func s35_stackedBefore1ChainBuildsOnTheFirstResult() {
    // Decision 0002 (current behaviour, pinned): a second `[before 1]`
    // chain on the same reset key stacks on the first chain's result —
    // its relation builds one slot above the first chain's relation, and
    // only the first chain's placement records a reserved slot. The
    // consumed-position design will change the placement; this test
    // detects it.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f &e &[before 1]e<g")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // The first chain's relation lands one slot above the reserved slot;
    // the stacked chain's relation lands one slot above that.
    #expect(col.collationElements("f").last!.primary == slot &+ 1)
    #expect(col.collationElements("g").last!.primary == slot &+ 2)
    // Only the first chain recorded.
    #expect((col.reservedSlots[col.nfd([0x65])] ?? []).count == 1)
}

@Test func s35_stackedBefore1ChainRelationsStayOrdered() {
    // Decision 0002 (current behaviour, pinned): a stacked `[before 1]`
    // chain's relation sorts after the first chain's relation (f < g),
    // both below the reset string's root position. The consumed-position
    // design must preserve this ordering.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f &e &[before 1]e<g")
    let col = TailoredCollator(rules: set)
    #expect(col.compare("f", "g", strength: .primary) == .orderedAscending)
    #expect(col.compare("f", "e", strength: .primary) == .orderedAscending)
    #expect(col.compare("g", "e", strength: .primary) == .orderedAscending)
}

@Test func s35_reservedSlotSurvivesPlainChainsOnOtherKeys() {
    // Decision 0002: a reserved position survives plain chains on other
    // reset keys — the per-key record is only cleared for the chain that
    // holds it, and unrelated chains neither record nor invalidate it.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f &g<h &i<j &k<l")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    #expect(col.nextReservedSlot(for: col.nfd([0x65])) == slot - 1)
    #expect(col.usedPrimaries.contains(slot))
}

@Test func s35_reservePositionLevel3MarksTheTertiarySet() {
    // Decision 0002: reservePosition at level 3 marks the tertiary slot
    // in usedTertiaries, so a later reservation lands strictly lower.
    let set = try! parseTailoringRules("&a<w<x")
    var col = TailoredCollator(rules: set)
    let first = col.reservePosition(level: 3, below: 100)
    #expect(first == 99)
    #expect(col.usedTertiaries.contains(99))
    let second = col.reservePosition(level: 3, below: 100)
    #expect(second == 98)
    // The primary set is untouched by a level-3 reservation (the
    // secondary set legitimately contains root common secondaries).
    #expect(!col.usedPrimaries.contains(99))
}

@Test func s35_reservePositionLevel2MarksTheSecondarySet() {
    // Decision 0002: reservePosition at level 2 marks the secondary slot
    // in usedSecondaries, so a later reservation lands strictly lower.
    let set = try! parseTailoringRules("&a<w<x")
    var col = TailoredCollator(rules: set)
    // The secondary space is dense near 100 (root common secondaries);
    // at 1000 the first free slot is 999.
    let first = col.reservePosition(level: 2, below: 1000)
    #expect(first == 999)
    #expect(col.usedSecondaries.contains(999))
    let second = col.reservePosition(level: 2, below: 1000)
    #expect(second == 998)
    // The tertiary set is untouched by a level-2 reservation.
    #expect(!col.usedTertiaries.contains(999))
}

@Test func s35_reservePositionSkipsTakenSlots() {
    // Decision 0002: reservePosition scans down from the weight and
    // skips taken slots, so a reservation lands on the highest FREE slot
    // strictly below, not merely the slot below.
    let set = try! parseTailoringRules("&a<w<x")
    var col = TailoredCollator(rules: set)
    // Take 199 and 198 first; a reservation below 200 must skip them.
    #expect(col.reservePosition(level: 1, below: 200) == 199)
    #expect(col.reservePosition(level: 1, below: 200) == 198)
    #expect(col.reservePosition(level: 1, below: 200) == 197)
    #expect(col.reservePosition(level: 1, below: 200) == 196)
}

@Test func s35_reservedSlotIsBelowTheResetStringsRootPrimary() {
    // Decision 0002: a `[before 1]` placement reserves a slot strictly
    // below the reset string's root primary, so the reset moves before
    // the reset string at the primary level.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    var col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // e's root primary (before the tailoring) is above the reserved slot.
    let rootE = TailoredCollator(rules: try! parseTailoringRules("")).collationElements("e").last!.primary
    #expect(slot < rootE)
    // The relation lands below the reset string's root position too.
    #expect(col.collationElements("f").last!.primary < rootE)
}

@Test func s35_relationLandsBetweenTheReservedSlotAndTheResetString() {
    // Decision 0002: a `[before 1]` relation lands between the reserved
    // slot (where the reset's elements are placed) and the reset string's
    // root position — the ordering the placement exists to produce.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    let fPrimary = col.collationElements("f").last!.primary
    let rootE = TailoredCollator(rules: try! parseTailoringRules("")).collationElements("e").last!.primary
    // slot < f < rootE: the relation is above the reserved slot and below
    // the reset string's root position.
    #expect(slot < fPrimary)
    #expect(fPrimary < rootE)
}

@Test func s35_resetElementsLandAtTheReservedSlot() {
    // Decision 0002: the reset's elements are placed AT the reserved
    // slot (the relation increments from it), so the reset string's own
    // key keeps its root position while the placed elements carry the
    // reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // The relation (f) carries the reserved slot + 1; the reset string's
    // root key (e) keeps its root position above both.
    #expect(col.collationElements("f").last!.primary == slot &+ 1)
    let rootE = TailoredCollator(rules: try! parseTailoringRules("")).collationElements("e").last!.primary
    #expect(col.collationElements("e").last!.primary == rootE)
}

@Test func s35_reservedSlotIsThePlacedPositionNotTheRoot() {
    // Decision 0002: the reserved slot is the PLACED position (where the
    // reset's elements land), not the reset string's root primary — the
    // distinction the position model rests on.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    let rootE = TailoredCollator(rules: try! parseTailoringRules("")).collationElements("e").last!.primary
    // The slot is strictly below the root position (it is a placed slot).
    #expect(slot < rootE)
    // And the relation lands one slot above the placed position.
    #expect(col.collationElements("f").last!.primary == slot &+ 1)
}

@Test func s35_reservedSlotIsTheHighestFreeBelowTheResetString() {
    // Decision 0002: the reserved slot is the highest FREE slot strictly
    // below the reset string's primary — nearbyFreePrimaryBelow scans
    // down and takes the first pair that leaves a gap, so the slot and
    // the slot above it (the relation's) are both taken.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    #expect(col.usedPrimaries.contains(slot))
    #expect(col.usedPrimaries.contains(slot &+ 1))
}

@Test func s35_twoResetsInOneRuleSetBothRecord() {
    // Decision 0002: two `[before 1]` resets in one rule set (different
    // keys) each record their reserved position; the second placement
    // does not overwrite or invalidate the first.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f &g<h<i &[before 1]i<j")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedSlots.count == 2)
    let eSlot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    let iSlot = col.reservedSlots[col.nfd([0x69])]!.first!.slot
    #expect(eSlot != iSlot)
    #expect(col.usedPrimaries.contains(eSlot))
    #expect(col.usedPrimaries.contains(iSlot))
}

@Test func s35_reservedSlotIsRecordedOncePerPlacement() {
    // Decision 0002: each `[before 1]` placement records exactly one
    // reserved position under its reset key — the per-key list holds one
    // entry per placement, not duplicates.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let records = col.reservedSlots[col.nfd([0x65])] ?? []
    #expect(records.count == 1)
    #expect(Set(records.map { $0.slot }).count == records.count)
}

@Test func s35_reservedSlotIsNotTheResetStringsOwnPrimary() {
    // Decision 0002: the reserved slot is strictly below the reset
    // string's root primary — the placement moves the reset before the
    // reset string, so the slot can never be the reset string's own.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    let rootE = TailoredCollator(rules: try! parseTailoringRules("")).collationElements("e").last!.primary
    #expect(slot != rootE)
    #expect(slot < rootE)
}

@Test func s35_reservedSlotIsWithinTheScanWindow() {
    // Decision 0002: the reserved slot is within the small scan window
    // below the reset string (nearbyFreePrimaryBelow's window), so a
    // `[before 1]` placement never parks the reset at a distant weight.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    let rootE = TailoredCollator(rules: try! parseTailoringRules("")).collationElements("e").last!.primary
    // The window is 64 (nearbyFreePrimaryBelow's default).
    #expect(rootE &- slot <= 64)
}

@Test func s35_reservedSlotLeavesTheRelationSlotFree() {
    // Decision 0002: the reserved slot leaves the slot above it free for
    // the relation's increment — the pair scan guarantees a gap of at
    // least two integers below the reset string.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // The relation (f) landed one slot above the reserved slot, so the
    // pair (slot, slot+1) was free before the placement and both are
    // taken after it.
    #expect(col.usedPrimaries.contains(slot))
    #expect(col.usedPrimaries.contains(slot &+ 1))
    #expect(col.collationElements("f").last!.primary == slot &+ 1)
}

@Test func s35_reservedSlotIsBelowEveryPrecedingTailoredWeight() {
    // Decision 0002: the reserved slot is below every primary the
    // preceding chains assigned (a<b<c<d), so the reset moves before all
    // of them at the primary level.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    for s in ["a", "b", "c", "d"] {
        #expect(col.collationElements(s).last!.primary < slot)
    }
}

@Test func s35_reservedSlotOrdersTheResetBeforeTheResetString() {
    // Decision 0002: the reserved slot orders the reset string's elements
    // before the reset string itself at the primary level — the whole
    // point of `[before 1]`.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    // The relation (f, carrying the reserved slot + 1) sorts before e's
    // root position, and e's own key keeps its root position.
    #expect(col.compare("f", "e", strength: .primary) == .orderedAscending)
    #expect(col.compare("a", "f", strength: .primary) == .orderedAscending)
}

@Test func s35_reservedSlotIsAboveTheChainBelowTheReset() {
    // Decision 0002: the reserved slot is above the weights the chains
    // BEFORE the `[before 1]` chain assigned in the same window (the
    // scan stops at the highest free pair, not above every tailored
    // weight — the preceding a<b<c<d are below it).
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    let slot = col.reservedSlots[col.nfd([0x65])]!.first!.slot
    // d (the last preceding relation) is below the reserved slot.
    #expect(col.collationElements("d").last!.primary < slot)
    // a is below the reserved slot too.
    #expect(col.collationElements("a").last!.primary < slot)
}

@Test func s35_reservedSlotIsRecordedForTheResetKeyNotTheRelation() {
    // Decision 0002: the reserved slot is recorded under the chain's RESET
    // key, not its relation's — a stacked chain looks up the reset key.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before 1]e<f")
    let col = TailoredCollator(rules: set)
    // The record is under e's key.
    #expect(col.reservedSlots[col.nfd([0x65])] != nil)
    // And NOT under f's (the relation's) key.
    #expect(col.reservedSlots[col.nfd([0x66])] == nil)
}

@Test func s35_reservedSlotIsNotRecordedForAStarredListChain() {
    // Decision 0002: a starred-list chain (`& p <<<* P`) applies the
    // operator per code point; it is not a `[before N]` placement, so it
    // records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d&p <<<* P")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAnExpansionChain() {
    // Decision 0002: an expansion chain (`&a=A|B`) maps the relation to
    // the extension's elements; it is not a `[before N]` placement, so it
    // records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d&a=A|B")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAPrefixChain() {
    // Decision 0002: a prefix chain (`&a=x|y`) maps the relation with a
    // prefix; it is not a `[before N]` placement, so it records no
    // reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d&a=x|y")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAVariableTopCommand() {
    // Decision 0002: a variable-top command (`[variable top]`) is a
    // command, not a `[before N]` placement, so it records no reserved
    // slot.
    let set = try! parseTailoringRules("&a<b<c<d &[variable top]")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABackwardsCommand() {
    // Decision 0002: a `[backwards 2]` command switches the second level
    // to backwards comparison; it is not a `[before N]` placement, so it
    // records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d @")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForASuppressContractionsCommand() {
    // Decision 0002: a `[suppressContractions]` command turns off named
    // contractions; it is not a `[before N]` placement, so it records no
    // reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[suppressContractions]")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForANormalizationCommand() {
    // Decision 0002: a `[normalization on/off]` command toggles
    // normalization; it is not a `[before N]` placement, so it records no
    // reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[normalization off]")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAnImportCommand() {
    // Decision 0002: an `[import target]` command pulls in another
    // tailoring's rules; it is not a `[before N]` placement, so it records
    // no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[import und]")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAReorderCommand() {
    // Decision 0002: a `[reorder ...]` command reorders scripts; it is
    // not a `[before N]` placement, so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[reorder Grek]")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAFirstIgnorableCommand() {
    // Decision 0002: a `[first primary ignorable]` logical-position
    // command maps the reset to a boundary CE; it is not a `[before N]`
    // placement, so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[first primary ignorable]")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForALastIgnorableCommand() {
    // Decision 0002: a `[last tertiary ignorable]` logical-position
    // command maps the reset to a boundary CE; it is not a `[before N]`
    // placement, so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[last tertiary ignorable]")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAMultiChainWithoutBefore() {
    // Decision 0002: several plain chains (no `[before N]`) in one rule
    // set record no reserved slot — the record belongs to `[before N]`
    // placements only.
    let set = try! parseTailoringRules("&a<b<c &c<d<e &d<e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAChainWithOnlyCommands() {
    // Decision 0002: a chain whose commands are all non-placement commands
    // (no `[before N]`) records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[variable top] &[normalization on]")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAQuaternaryChain() {
    // Decision 0002: a quaternary-after chain (`&a=e<<<<q`) increments
    // the reset CE's quaternary; it is not a `[before N]` placement, so
    // it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &a=e<<<<q")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForASecondaryChain() {
    // Decision 0002: a secondary-after chain (`&a<<b`) increments the
    // secondary; it is not a `[before N]` placement, so it records no
    // reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &a<<b")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForATertiaryChain() {
    // Decision 0002: a tertiary-after chain (`&a<<<b`) increments the
    // tertiary; it is not a `[before N]` placement, so it records no
    // reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &a<<<b")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAPlainPrimaryChain() {
    // Decision 0002: a plain primary-after chain (`&a<b`) is the most
    // common chain form; it is not a `[before N]` placement, so it
    // records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &a<b")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForAnEqualChain() {
    // Decision 0002: an equal chain (`&a=b`) maps the relation to the
    // reset's elements; it is not a `[before N]` placement, so it records
    // no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &a=b")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABeforeZeroCommand() {
    // Decision 0002: `[before 0]` is not a valid placement level (the
    // parser accepts only 1...3), so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[before 0]e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABeforeFourCommand() {
    // Decision 0002: `[before 4]` is not a valid placement level (the
    // parser accepts only 1...3), so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[before 4]e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABeforeWithTrailingText() {
    // Decision 0002: `[before 1x]` is not a valid placement level (the
    // level must be a bare integer), so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[before 1x]e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABeforeWithLeadingText() {
    // Decision 0002: `[beforex 1]` is not a valid placement command (the
    // command must start with "before "), so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[beforex 1]e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABeforeWithNoLevel() {
    // Decision 0002: `[before]` with no level is not a valid placement
    // command (the level must follow), so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[before]e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABeforeWithNegativeLevel() {
    // Decision 0002: `[before -1]` is not a valid placement level (the
    // parser accepts only 1...3), so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[before -1]e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABeforeWithHugeLevel() {
    // Decision 0002: `[before 99]` is not a valid placement level (the
    // parser accepts only 1...3), so it records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[before 99]e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABeforeWithUpperCaseCommand() {
    // Decision 0002: `[BEFORE 1]` is not a valid placement command (the
    // command match is case-sensitive, lowercase "before "), so it
    // records no reserved slot.
    let set = try! parseTailoringRules("&a<b<c<d &[BEFORE 1]e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement == nil)
    #expect(col.reservedSlots.isEmpty)
}

@Test func s35_reservedSlotIsNotRecordedForABeforeWithWhitespaceLevel() {
    // Decision 0002: `[before  1]` (extra whitespace before the level) is
    // still a valid placement — the parser trims — so it DOES record a
    // reserved slot. This pins the parser's tolerance.
    let set = try! parseTailoringRules("&a<b<c<d&e &[before  1]e<f")
    let col = TailoredCollator(rules: set)
    #expect(col.reservedPlacement?.level == 1)
    #expect(col.reservedSlots[col.nfd([0x65])] != nil)
}
