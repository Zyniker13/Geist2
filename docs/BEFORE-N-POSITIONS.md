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