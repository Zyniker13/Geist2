# Status

- **Current milestone:** M5 — in progress.
- **Last done (M4):** the CLDR root collation (allkeys_CLDR.txt) generated into its own table and selectable via `CollationSource`; the engine threads the source through collation elements, sort keys, and comparison. Every line of both CLDR conformance files passes (210,186 lines each, 31 surrogate lines skipped). CI green on both platforms.
- **Last done (M3):** variable weighting (UTS #10 section 4): the shifted, blanked, and shift-trimmed options with the fourth level for shifted variables (Table 11). Every line of CollationTest_SHIFTED_SHORT.txt passes (31 surrogate lines skipped); blanked and shift-trimmed covered by section-numbered tests. CI green on both platforms.
- **Last done (M2):** sort keys and non-ignorable comparison (UTS #10 sections 7.3, 7.4): level separators, identical level, incremental comparison; discontiguous contraction matching (S2.1, D33–D35) with the blocking-context rule; implicit-weight pairs for the @implicitweights families and Han (10.1.3, Table 16) and unassigned code points (10.1.2). Every line of CollationTest_NON_IGNORABLE_SHORT.txt passes (31 surrogate lines skipped as unrepresentable in a Swift String); the seeded-string invariants hold. check.sh green.
- **Last done (M1):** collation elements from NFD text against the DUCET (UTS #10 sections 7.2, 7.3, 10.1): longest-match contractions, implicit-weight ranges, unassigned-code-point implicit weights; section-numbered tests; allkeys conformance test checks every one of the 40,467 DUCET entries' weights. CI green on both platforms.
- **Last done (M0):** package with the pinned normalization dependency (0.1.1); `scripts/check.sh`; CI workflow; vendored `allkeys.txt`, `UnicodeData.txt`, `PropList.txt`, and both `*_SHORT.txt` files with `SOURCE.md`; DUCET generator (string literals); UCA harnesses. CI green on both platforms.
- **Next step:** M5 — finish the settings. Done: the `CollationSettings` struct, the `Collator` value, the ICU `collationtest.txt` parser, numeric ordering (`kn`, tested), the U+FFFE primary-level reserved weight (tested), and a harness passing every root-collation block using strength, alternate=non-ignorable, and numeric (36 comparisons). Still to implement for M5's Done-when, in rough order of self-containment: (1) the U+FFFE merged-sort-key semantics — U+FFFE (primary 0200) must act as a segment separator so `sortkey(a + U+FFFE + b) == mergeSortkeys(sortkey(a), sortkey(b))`, and on the identical level it needs a minimal unique low weight below U+0000 (UTS #10 section 10.1.5); (2) backwards secondary (`kb`) — the reversal range is unverified against the conformance data; (3) case level (`kc`) and case first (`kf`) — need the CLDR case weights; (4) script and group reordering (`kr`); (5) the CLDR variable set for shifted (`kv`/maxVariable: spaces and punctuation only, not symbols). The harness skips the blocks for the unfinished settings until they land. Then every root-collation `collationtest.txt` block must pass.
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