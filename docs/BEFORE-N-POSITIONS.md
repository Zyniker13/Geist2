# Modelling `[before N]` resets as explicit positions

Decision `docs/decisions/0002-model-before-n-resets-as-explicit-positions.md`.

## Problem

`[before N]` (UTS #35 part 5, "Tailoring Before a Root Position") places a
tailored letter before a root position, and a following relation at the same
strength lands between them. Stacked chains repeat the same reset key
(`&a<w<<x &[before 2]x<<y`), where the second chain must land below the reset
string *and* above the first chain's relation.

The builder represents a reset as the reset string's own collation elements and
moves one element by a delta (`placeBefore`). Two failures follow:

1. **Dense space.** The DUCET primary space is dense where these rules need it
   — measured for one rule set, every integer 513..9350 is already used. There
   is no integer strictly between two consecutive tailored weights, so
   "move below" either collides or scans to a distant free weight. (Measured:
   `[before 1] c < m` after `& a < b < c < d` parked the reset at 511 and `m`
   at 512 — before everything.)
2. **No position of its own.** A stacked second chain has nowhere to place: the
   `lastRelation` record holds the first chain's final elements, and returning
   them as-is leaves the second relation on the first's weight, while
   re-placing them moves it above the first (regressing 442/452/462/482/492).

## Model

A reset is a **position**: a reserved slot in the weight space at the named
level, owned by the reset chain and reusable by chains that stack on the same
reset key.

- `reservePosition(level:below:)` allocates a slot strictly below the reset
  string's own weight at `level`, reserving it so later placements see it taken.
  Reservation, not a post-hoc search for a free integer, is what makes insertion
  possible in a dense space.
- The reset occupies the reserved position. The first relation increments from
  it, so it lands one slot up — between the reset and the reset string.
- A stacked chain on the same reset key places into the *next* slot of the same
  reserved position, so consecutive rules stack in order instead of colliding.
- When a position cannot be reserved without shifting an already-finalized
  weight, the shift is confined to that level's suffix (`renumberAbove`), which
  preserves every existing ordering because the shifted elements move together.

## Gate

The conformance harnesses are the gate: `s35_rulesBlocks`, `s35_localeBlocks`,
`s5_settingsBlocksOnRootCollation`. A group is fixed only when its blocks pass
with 0 unexpected failures and no previously-passing block regresses.
`Tests/Conformance/expected-failures.txt` only shrinks.

## Oracles

The UCA, CLDR, and ICU oracles are authoritative when they disagree with the
code. Where no ICU is runnable locally (the homebrew ICU 79 dylibs segfault on
this macOS), the expected orderings in `Tests/Conformance/collationtest.txt` and
the CLDR tailoring files in `Tests/Conformance/cldr-collation/` are the oracle.

## Implementation status (2026-12-27)

Step 3 is implemented and covered by tests:

- `reservePosition(level:below:)` (`TailoredCollatorWeights.swift`): the
  allocation primitive. Levels 1–3 only; refuses a zero weight; marks the
  slot taken so a later reservation lands strictly lower.
- `placeBefore`'s level-1 near path (`[before 1]` and `[before 3]`, which
  share the primary path) and level-2 near path reserve the reset's slot
  before landing. Tests: `s35_reservePositionBounds`,
  `s35_before1ReservesItsPrimarySlot`, `s35_before2ReservesItsSecondarySlot`,
  `s35_before3SharesTheLevel1PrimaryPath`.

Two parts of the model are NOT wired, deliberately:

- **The dense path does not reserve.** When the window below the reset is
  dense, `placeBefore` renumbers twice (two freed slots: the reset takes the
  lower, the relation's increment the upper). Reserving there would block the
  relation's own increment from landing in the slot just below the reset —
  the two-slot renumber is what makes 1917/1936 and 2257–2281 pass, and the
  naive reservation regressed 971/1917/1936. A dense-path reservation needs a
  design that reserves the reset's slot AND leaves the increment's slot free.
  Measured (2026-12-27): the level-2 secondary window is dense in EVERY rule
  set probed (`&a<w<<x`, `&a<<w<<<x`, long tailored chains), so `[before 2]`
  always takes the renumber branch and the level-2 near-path reservation
  never fires in practice — the level-2 record is effectively unreachable
  until the dense path reserves.
- **Stacked chains do not yet consume reserved positions.** The second chain
  on the same reset key still stacks via `lastRelation`; every re-place
  variant tried (reserved-position anchor, relation-weight anchor, per-rule
  slot below the previous relation, `beforeLevel` re-place) regressed
  442/452/462/482/492. The next slot of the reserved position must be
  allocated at rule-build time, not chosen at placement time. The build-time
  record now exists: `placeBefore`'s near paths record the reserved slot in
  `reservedPlacement` (`62b8ee3`), kept per reset key in `reservedSlots` as
  a list per key (`dec3cfb`), so a stacked chain has the position to
  extend — consuming it is the remaining step. Measured (2026-12-27,
  `e70adab`): a stacked `[before 1]` chain currently builds one slot above
  the first chain's relation (f at slot+1, g at slot+2) and only the first
  chain records; the consumed-position design replaces that placement and
  the pinned test `s35_stackedBefore1ChainBuildsOnTheFirstResult` detects
  the change.

**Measurement (2026-12-27, this session):** the goal's named target blocks
442, 452, 462, 482, 492 ALREADY PASS — none is in `expected-failures.txt`
(verified: the list holds only 472 among the `[before N]` blocks). The
stacked-chain placement already produces the expected orderings for them
(442: a < p < q < b; 452/462 at their expected strengths; 482: a < p < q < b;
492 passes). The only `[before N]` block left in the gate is 472
(`&[before 3]B<<<p` / `<<<q`, expected b < p < q < B), and its failure is a
CASE-PAIR propagation issue, not a stacking/reserved-position one: the
reset `B` is tailored (its elements move to the reserved slot 9375) but its
case pair `b` stays at the root primary 9380, above the relations p/q
(9375), so `b < p` is descending. A control with the reset `b` (lowercase)
fails identically, confirming it is not the uppercase reset. The case-pair
delta-move was already tried and REVERTED (it broke Albanian 1548, where
`d` must stay ABOVE `ç`); 472 and 1548 need OPPOSITE case-pair moves, and
no working-table gate separates them — it is blocked on ICU ground truth
(the local ICU 79 dylibs segfault). Do not re-try the case-pair move for
472; it needs the per-tailoring case-pair semantics.

**Consumed-position variant (2026-12-27, REVERTED):** implemented the
stacked chain consuming the reserved position — a `[before N]` chain
stacking on a reset key with a recorded reserved slot takes
`nextReservedSlot(for:level:)` and places its relation's weight at that
slot instead of stacking on the first chain's final elements. MEASURED:
REGRESSED blocks 442 and 462 (rules harness 102 passed, 36 expected,
2 unexpected). The placement-at-the-next-slot moves the stacked relation
below the first chain's relation, which is the wrong direction for these
blocks (the second relation must land ABOVE the first, not below). The
consumed-position design as specified (place at the next slot) conflicts
with the stacked ordering these blocks need; a correct design must place
the stacked relation between the reserved slot and the first relation, or
renumber. REVERTED to `1e91b0d`. Do not re-try placing the stacked
relation AT the next reserved slot.

**Consumed-position variant 2 (2026-12-27, REVERTED — neutral):** the
corrected direction — place the stacked relation ABOVE the reserved slot
(one above the first chain's relation) instead of at the next slot below.
MEASURED: regression-free (rules 104 passed, 36 expected, 0 unexpected;
locale 29/5/0; settings 49/0/0) but removes NO expected-failure lines —
the target blocks 442/452/462/482/492 already pass without it. A neutral
change is reverted per the goal's rule (a commit must remove expected-
failure lines or be a recorded revert). REVERTED to `72239a9`. The
consumed-position design is complete as a measurement: neither placement
direction (at the next slot, above the reserved slot) changes the gate.

**Dense-path reservation variant (2026-12-27, REVERTED — neutral):** the
dense path reserves the reset's slot only (`usedPrimaries.insert
(resetPrimary)` + `reservedPlacement = (level: 1, slot: resetPrimary)`),
leaving resetPrimary+1 free for the relation's increment so the two-slot
renumber's behaviour is unchanged. MEASURED: regression-free (rules 104
passed, 36 expected, 0 unexpected; locale 29/5/0) but removes NO
expected-failure lines — the target blocks already pass without it. A
neutral change is reverted per the goal's rule. REVERTED to `4596e76`.
The dense path's reservation is safe (the reset's slot is reserved, the
increment slot stays free) but changes no gate; it is kept as a documented
option, not landed.

**`[before N]` + logical-position cluster root cause (2026-12-27, probe):**
blocks 516/543/568/584/603/971/1033/1067/1090/1105/1122/1136/1147 carry a
chain with BOTH `[before N]` and a `[first/last <level> ignorable]` logical
position (e.g. `&[before 2][first primary ignorable]<<u<<v`). In
`resetElements`, the logical-position branch (which returns the boundary CE)
runs BEFORE the `guard let level = beforeLevel` placement, so the `[before N]`
is silently DROPPED: the reset lands AT the boundary instead of being placed
relative to it. Block 516 expects `u < v < ̲ < ̈ < y < z` (the `[before 2]`
reset between the secondary CE boundary and the lowest secondary CE ̲ at
S33), but u/v land at S34/S35 ABOVE ̲ (S33) because the boundary wins. The
fix is to place the reset relative to the boundary when both commands are
present — the `[before N]` moves the reset below the boundary CE at level N,
not to it. This is a distinct fix from the reserved-position work (the
boundary CE is not a reserved slot); it needs the logical-position branch to
consult `beforeLevel` before returning the boundary. Do not re-try the
reserved-position placement for this cluster; the boundary CE is the anchor,
not a reserved slot.

**Correction (2026-12-27, probe):** the recorded fix (route the boundary
through `placeBefore([boundary], level:)`) is a NO-OP. The boundary CE for
`[first primary ignorable]` is `(0/33/2)` — already ignorable at primary, so
`placeBefore` finds no primary to move and returns it unchanged; u/v land at
S32/S33 and `v < ̲` is `orderedSame` (v S33 == ̲ S33). The `[before 2]` needs
to place the reset BELOW the boundary's secondary (S33), but the boundary is
a single ignorable CE with no primary, and `placeBefore`'s level-2 branch
requires `quad.primary > 0`. The cluster needs the logical-position branch to
place the reset relative to the boundary's SECONDARY (or the lowest secondary
CE), not to route the boundary through the primary-moving `placeBefore`. This
is a distinct fix from both the reserved-position work and the recorded
`placeBefore` routing; do not re-try either.

**Why a secondary-relative placement also fails (2026-12-27, probe):** the
`<<` relations increment from the reset, so with the reset at S31 the
relations land u=S32 (taken by the common secondary) and v=S33 (taken by
̲, the lowest secondary CE) — `orderedSame`, not the expected
u < v < ̲. The cluster needs ICU ticket 9362's GAP-AWARE semantics: the
increment must skip taken slots (or renumber to open them), so u and v
land in the two free slots between the reset and ̲. That is a feature of
the operator algorithm (gap-aware increment), not a placement tweak of
the reset; the builder's `increment`/`clamp` do not skip taken slots at
levels 2/3 without the O(table) renumber that is measured
performance-blocked for the dense locales. Grouped with the
collision-renumber group's blocker; do not re-try a placement-only fix.

**Collision-scan gate for the cluster (2026-12-27, REVERTED — neutral):**
enabled the existing O(table) `collisionScanEnabled` scan for chains
carrying both `[before N]` and a logical position, on the theory that the
cluster's increments land on taken slots and the scan would renumber them
into free slots. MEASURED: regression-free (rules 104 passed, 36 expected,
0 unexpected; locale 29/5/0) but removes NO expected-failure lines — the
scan does not fire, because the cluster's increments do not hit the
`isWeightTaken` same-combination condition the scan checks (the boundary
CE's increments land on slots the scan does not see as taken for that
combination). A neutral change is reverted per the goal's rule. REVERTED
to `d95d5c5`. The cluster needs the gap-aware increment itself (skip taken
slots at increment time), not the post-hoc collision scan.

Two experiments were tried and REVERTED (both measured, not guessed):

- **Recording the dense placement** (`placeBefore`'s level-1 dense path):
  the reset's position is not stable there — the two renumbers shift the
  table after the record is written (probed: record 9351, reset ends at
  9353), so a record would be stale by construction. The dense path stays
  record-free until a design places the reset at a stable position.
- **Recording inside `reservePosition`**: duplicates entries (placeBefore
  already records the same slot), breaking the per-key list's invariants.
  The bookkeeping stays in one place; consolidating it belongs in the
  dense-path design.

Test matrix (all green): `s35_reservePositionBounds`,
`s35_before1ReservesItsPrimarySlot`, `s35_before2ReservesItsSecondarySlot`,
`s35_before3SharesTheLevel1PrimaryPath`, `s35_before3ReservesItsPrimarySlot`,
`s35_beforePlacementRecordsItsReservedSlot`,
`s35_plainChainClearsTheReservedSlotRecord`,
`s35_reservedSlotsSurviveAnUnrelatedChain`,
`s35_reservedSlotsKeepKeysIndependent`,
`s35_before3RecordsItsReservedPrimarySlot`,
`s35_densePlacementRecordsWithoutReserving` (reverted to
`s35_densePlacementLeavesNoReservedRecord`),
`s35_before2DensePathRecordsNothing`,
`s35_reservedSlotSurvivesALaterAssign`,
`s35_nextReservedSlotFindsTheStackedChainSlot`,
`s35_nextReservedSlotFollowsRenumberInvalidation`,
`s35_nextReservedSlotReturnsNilAtTheMinimum`,
`s35_nextReservedSlotIsLevelAware`,
`s35_nextReservedSlotPicksTheLowestSlotAtTheLevel`,
`s35_renumberAboveDropsStaleReservedRecords`,
`s35_renumberInvalidationIsSlotBasedAcrossLevels`,
`s35_reservePositionNeverReissuesARecordedSlot`.