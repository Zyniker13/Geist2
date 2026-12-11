# Status

- **Current milestone:** M6 — in progress.
- **Last done (M5):** settings complete for the root collation; every root-collation `collationtest.txt` block passes (49 comparisons, 0 failures).
- **Last done (M6, parser):** the LDML tailoring rule parser (UTS #35 part 5): resets (`&`), the `=`, `<`, `<<`, `<<<`, `<<<<` operators with starred (`*`) list forms and `-` ranges, prefixes (`|`), expansions (`/`), `[command]` handling, apostrophe quoting, `\u`/`\U`/`\x` escapes, comments, `** test:` title lines (skipped), whitespace-free `&` chain separators, and `@` (= `[backwards 2]`, ICU 9956). 15 section-numbered tests.
- **Last done (M6, builder):** `TailoredCollator` applies the rules on a working weight table seeded from the root: the operator algorithm (increment with common-value resets 0020/0002, gap clamping via sorted level indexes — no full-table scans), `[before N]` placement with stacking, `[first/last <level> ignorable]` logical positions (UTS #35 part 5, "Specifying Logical Positions") with stacking — the boundary CE carries its higher-level weights so a relation after the last primary ignorable clears them — starred lists that increment per code point, multi-code-point reset strings (concatenation fallback), and identity-source closure for `=` relations. The `@ rules`-block harness runs 141 blocks: 58 fully pass, 83 listed in `expected-failures.txt` with reasons, 0 parse errors, 0 unexpected. `CollationElement` gained a `quaternary` field; `buildSortKey` emits L4 when a tailoring placed a weight there.
- **Next step:** M6 — shrink the expected-failures list. Largest groups: prefix (context-before) mappings and contraction partial-match backout; see the skill's "M6 prefix mappings" section (prefix matching is verified working; the real gap is multi-code-point contraction-reset unit ordering). Then remaining logical positions (`[first ...]`), `[import]`, `[suppressContractions]`. Then M7 (locale tailorings + case data), M8 (performance), M9 (release).
- **Blocked on:** nothing.
- **CI note (2026-12-10):** the DUCET generator packs entries and implicit ranges as string-literal hex decoded at first use; the build stays well under 1 GB. Never print a whole generated file or data file.
- **Debugging note:** a parser/builder `while` loop that never advances hangs standalone and aborts the test runner under memory pressure ("Object was retained too many times"); diagnose with a standalone binary against the built lib plus `sample <pid>`.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, STATUS, and decision 0001.
- 2026-12-10: M0 — package skeleton with pinned swift-unicode-normalization 0.1.1; check.sh; CI workflow; vendored DUCET + UCA test files with SOURCE.md; DUCET table generator (string literals); UCA harnesses parse 212,066 lines each; check.sh green; CI green on both platforms.
- 2026-12-10: M1 — collation elements (NFD → DUCET weights) with longest-match contractions and implicit weights; section-numbered tests; allkeys conformance test passes all 40,467 entries; check.sh green; CI green on both platforms.
- 2026-12-10: M2 — sort keys, discontiguous contraction matching (blocking context), implicit-weight pairs (families, Han, unassigned); NON_IGNORABLE_SHORT passes every line; seeded-string invariants hold; check.sh green.
- 2026-12-10: M3 — variable weighting (shifted, blanked, shift-trimmed); SHIFTED_SHORT passes every line; check.sh green; CI green on both platforms.
- 2026-12-10: M4 — CLDR root collation table + conformance harnesses; both CLDR files pass every line; check.sh green.