# 0002: Model [before N] resets as explicit positions

## Context

The tailoring builder assigns collation elements from a dense DUCET weight space and, for `[before N]` (tailoring before a root position, UTS #35 part 5) and for stacked chains that reset the same string (`&a<w<<x &[before 2]x<<y`), has no way to give the reset and each relation their own weight slots. The DUCET primary space is dense in the windows these rules need (measured: every integer 513..9350 used for one rule set), so picking an existing free integer parks a reset at a distant weight or collides with the relation. Four placement-only approaches and three renumber variants were tried and each regressed passing blocks (442/452/462/482/492) or hung the locale harness (ja/standard build 66 s). The common root cause: a reset is a single collation element moved by a delta, and a stacked second chain has no position of its own to place into.

## Decision

Model each `[before N]` reset as an explicit **position** — a reserved slot in the weight space at the named level — that both the reset chain and any stacked chain place into, instead of moving one element by a delta:

- A `[before N]` reset reserves a position below the reset string's own weight at level N. The reset occupies that position; the first relation occupies the next slot up; a stacked second chain on the same reset key places its relation into the next slot again, so consecutive rules stack in order instead of colliding.
- Positions are allocated from the working table's used-weight set with gap-aware reservation (reserve, then fill), and the reservation is what makes insertion possible in a dense space — not a post-hoc search for a free integer.
- The same model serves the stacked `[before 2]` family (blocks 2257, 2265, 2273, 2281, 2369): the second chain places into the position the first chain reserved, one slot above it.
- Renumbering is used only when a position cannot be reserved without shifting an already-finalized weight, and the shift is confined to the affected level's suffix.

No block is removed from the 0.2.0 gate by this decision; `Tests/Conformance/expected-failures.txt` only shrinks when a block passes.

## Consequences

- The builder gains a position-allocation step in `TailoredCollatorRules`/`TailoredCollatorWeights`; `placeBefore`'s delta-move and the `lastRelation` element-stacking are replaced by positions.
- The conformance harnesses (`s35_rulesBlocks`, `s35_localeBlocks`, `s5_settingsBlocksOnRootCollation`) are the gate: a group is fixed only when its blocks pass with 0 unexpected failures and no previously-passing block regresses.
- The UCA, CLDR, and ICU oracles are authoritative when they disagree with the code; where no oracle is available locally (the homebrew ICU 79 dylibs segfault on this macOS), the expected orderings in `Tests/Conformance/collationtest.txt` and the CLDR tailoring files are the oracle.
- Work proceeds largest group first; the design note is `docs/BEFORE-N-POSITIONS.md`.