# Changelog

swift-unicode-collation follows semantic versioning. The collation data
is pinned to Unicode 18.0.0 and the CLDR `common/collation` tailorings;
the one dependency, swift-unicode-normalization, is pinned to `0.1.1`
(the same Unicode version) and must move together with a data update.

## 0.1.0

First release.

- **M0** — package skeleton: SPM library `UnicodeCollation`, pinned
  swift-unicode-normalization `0.1.1`, `scripts/check.sh` gate, CI on
  macOS and Linux, the vendored Unicode 18.0.0 collation files with
  `SOURCE.md`, the DUCET table generator (string-literal hex decoded at
  first use), and the UCA test harnesses.
- **M1** — collation elements: NFD text to DUCET weights with longest-match
  contractions and implicit weights (UTS #10 sections 7.2, 10.1). All
  40,467 `allkeys.txt` entries match.
- **M2** — sort keys: level separators, U+FFFE merge fields, implicit-weight
  pairs, and discontiguous contraction matching (UTS #10 sections 7.3,
  10.1.3, 10.1.5).
- **M3** — variable weighting: non-ignorable, blanked, and shifted
  (UTS #10 section 4).
- **M4** — the CLDR root collation table and its conformance harnesses.
- **M5** — collation settings: strength, backwards secondary, case level,
  case first, numeric ordering, and script reordering (UTS #35 part 5).
- **M6** — the LDML tailoring rule syntax: resets, the `=`, `<`, `<<`,
  `<<<`, `<<<<` operators with starred list forms and ranges, `[before N]`,
  logical positions, expansions, prefixes, quoting and escapes, and the
  `TailoredCollator` builder.
- **M7** — every CLDR locale tailoring: the 135 vendored
  `common/collation/*.xml` files, resolved `[import]`, packed into one
  hex blob; `LocaleCollator` selects by locale identifier with CLDR's
  fallback, the `@collation=` keyword form, collation-type fallback (ICU
  ticket 10149), and `[backwards 2]`.
- **M8** — performance: a benchmark and a sub-linear scaling test in the
  quick gate, with the numbers in `docs/PERF.md`; fast paths for
  already-NFD text, the tailoring's per-scalar root fallback, and the
  locale collator's build-once collator.
- **M9** — this README API guide (verified by `ReadmeExampleTests`), this
  changelog, and the `v0.1.0` tag.