# Status

- **Current milestone:** M7 — nearly complete.
- **Last done (M7):** CLDR locale tailorings. The generator parses the 135 vendored `common/collation/*.xml` files, resolves `[import]` (24 targets, 23 resolvable), and packs 159 `(locale, type)` tailorings into `GeneratedCLDRLocales.swift` as one hex blob decoded at first use. `LocaleCollator` selects by locale identifier with CLDR fallback (`de-AT` → `de` → root; `-u-co-phonebk` → phonebook; `@collation=` keyword form; collation-type fallback per ICU ticket 10149) and honours `[backwards 2]`. The `@ locale`-block harness runs 34 blocks: 28 pass, 6 listed in `expected-failures.txt` with reasons (et/sq `[before 1]` placement, da caseFirst, de-u-kv and fr@ collation keywords, el-u-kr script reordering), 0 unexpected. A test builds every CLDR locale/type without error (159/159). Three performance fixes landed: the table decoder parses hex from a byte buffer (first-use decode 34s → 0.7s), the clamp's next-weight lookup binary-searches the sorted level index, and `[before N]` placement uses a used-primaries Set instead of rebuilding the index (ja/standard 44s → 1.1s).
- **Last done (M6):** tailoring rules complete to the ROADMAP's "Done when". The LDML rule parser and the `TailoredCollator` builder handle resets, the `=`, `<`, `<<`, `<<<`, `<<<<` operators with starred (`*`) list forms and `-` ranges, `[before N]`, `[first/last <level> ignorable]` logical positions (with stacking and higher-level-weight boundaries), expansions, prefixes, quoting/escapes, and `@` (= `[backwards 2]`). The `@ rules`-block harness runs 141 blocks: 58 fully pass, 83 listed in `expected-failures.txt` with reasons, 0 parse errors, 0 unexpected. Section-numbered tests cover each operator and option. Remaining listed gaps (multi-code-point contraction-reset unit ordering, `[before N]` + logical position, `[import]`, `[suppressContractions]`) are data- or M7-dependent and documented in the skill.
- **Next step:** M7 gate — run `scripts/check.sh`, commit, push, verify CI; then M8 (performance benchmark and scaling test).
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
- 2026-12-11: M6 — tailoring rules complete to the ROADMAP's "Done when": LDML parser + TailoredCollator builder (operators, starred lists, [before N], logical positions, expansions, prefixes, @), 141 @ rules blocks (58 pass, 83 listed with reasons, 0 unexpected), section-numbered tests; check.sh green; CI green on both platforms.
- 2026-12-11: M7 — CLDR locale tailorings: generator parses the 135 vendored collation XMLs, resolves [import], packs 159 (locale, type) tailorings; LocaleCollator selects by identifier with CLDR fallback, @collation= keyword form, type fallback (ICU 10149), and [backwards 2]; 34 @ locale blocks (28 pass, 6 listed, 0 unexpected); a test builds every locale/type (159/159); table decoder 34s → 0.7s, clamp binary-search, used-primaries Set for [before N] (ja/standard 44s → 1.1s); check.sh green.