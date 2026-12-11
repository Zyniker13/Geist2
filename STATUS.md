# Status

- **Current milestone:** M6 — in progress.
- **Last done (M5):** settings complete for the root collation. Done: the `CollationSettings` struct, the `Collator` value, the ICU `collationtest.txt` parser, numeric ordering (`kn`), the U+FFFE primary-level and identical-level reserved weights, U+FFFE merged-sort-key field interleaving, and backwards secondary (`kb`, D46 reversed-order scan per U+FFFE segment). The harness passes every root-collation block it runs (49 comparisons, 0 failures). The remaining settings — case level (`kc`), case first (`kf`), script/group reordering (`kr`), CLDR variable set for shifted (`kv`/maxVariable) — appear only in `@ rules`/`@ locale` blocks, so they land with M6/M7. Section-numbered tests cover strength, backwards secondary, and alternate.
- **Last done (M6, parser):** the LDML tailoring rule parser (UTS #35 part 5): resets (`&`), the `=`, `<`, `<<`, `<<<`, `<<<<` operators with starred (`*`) list forms, prefixes (`|`), expansions (`/`), apostrophe quoting, `\u`/`\U` escapes, and comments. Section-numbered tests cover each operator and option. Fixed a parser infinite loop where the `=` operator did not consume its character.
- **Next step:** M6 — the rule builder: apply tailored weights between neighbors with canonical closure so canonically equivalent strings stay equal; make every `collationtest.txt` `@ rules` block pass or list it with a reason.
- **Blocked on:** nothing.
- **CI note (2026-12-10):** the DUCET generator packs entries and implicit ranges as string-literal hex decoded at first use; the build stays well under 1 GB. Never print a whole generated file or data file.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, STATUS, and decision 0001.
- 2026-12-10: M0 — package skeleton with pinned swift-unicode-normalization 0.1.1; check.sh; CI workflow; vendored DUCET + UCA test files with SOURCE.md; DUCET table generator (string literals); UCA harnesses parse 212,066 lines each; check.sh green; CI green on both platforms.
- 2026-12-10: M1 — collation elements (NFD → DUCET weights) with longest-match contractions and implicit weights; section-numbered tests; allkeys conformance test passes all 40,467 entries; check.sh green; CI green on both platforms.
- 2026-12-10: M2 — sort keys, discontiguous contraction matching (blocking context), implicit-weight pairs (families, Han, unassigned); NON_IGNORABLE_SHORT passes every line; seeded-string invariants hold; check.sh green.
- 2026-12-10: M3 — variable weighting (shifted, blanked, shift-trimmed); SHIFTED_SHORT passes every line; check.sh green; CI green on both platforms.
- 2026-12-10: M4 — CLDR root collation table + conformance harnesses; both CLDR files pass every line; check.sh green.