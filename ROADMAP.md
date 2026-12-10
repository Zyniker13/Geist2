# Roadmap

Goal: `swift-unicode-collation` 0.1.0, a Swift library (5.10+, macOS 13+, iOS 16+, Linux) that compares and sorts strings exactly as the Unicode Collation Algorithm (UTS #10) and the LDML collation rules (UTS #35, part 5) define it, for one pinned Unicode version, with identical results on every platform. It covers the DUCET, the CLDR root collation, every collation setting, the tailoring rule syntax, and every CLDR locale tailoring.

Fixed choices:
- Swift Package Manager only; one library product, `UnicodeCollation`; MIT license.
- The only dependency is `swift-unicode-normalization` for NFD (decision 0001). No use of Foundation's `compare(options:locale:)`, `localizedCompare`, ICU through a system module, or any C code: they follow each platform's own data and differ between macOS and Linux.
- `scripts/check.sh` runs exactly what CI runs (`ubuntu-latest` and `macos-latest`, free on public repositories).
- The Unicode version is 18.0.0, and the CLDR and ICU releases are the ones built on Unicode 18.0.0. `Tests/Conformance/SOURCE.md` names every version, URL, and license (all Unicode License v3).
- Collation data (the DUCET from `allkeys.txt`, the CLDR root from `allkeys_CLDR.txt`, and the CLDR tailoring rules from `common/collation/*.xml`) is turned by a script in `scripts/` into Swift tables. Generated tables are string literals decoded at first use, never large typed array or dictionary literals (those take the compiler past 14 GB). The generated files are committed with the source version in their header, and `scripts/check.sh` regenerates them and fails on any difference.
- API: a `Collator` value built from a locale identifier (BCP 47 with `-u-co`, `-u-ks`, `-u-ka`, `-u-kb`, `-u-kc`, `-u-kf`, `-u-kn`, and `-u-kr`) or from explicit settings, with `compare(_:_:)`, `sortKey(_:) -> [UInt8]`, and `sorted(_:)`, working on `String`, `Substring`, and sequences of `Unicode.Scalar`. Comparing two strings must not build their whole sort keys: compare incrementally and stop at the first difference.
- The spec is UTS #10 and UTS #35. ICU's code is under a permissive license, but write from the two specs; use ICU only through its test data.

Oracles:
- `CollationTest_NON_IGNORABLE_SHORT.txt` and `CollationTest_SHIFTED_SHORT.txt` (unicode.org/Public/UCA/18.0.0/CollationTest.zip): each line must compare less than or equal to the next under the DUCET, as the files' own header explains, including its rule for lines that tie.
- CLDR's `CollationTest_CLDR_NON_IGNORABLE.txt` and `CollationTest_CLDR_SHIFTED.txt` (`common/uca/`) in the same way under the CLDR root collation.
- ICU's `collationtest.txt` (`icu4c/source/test/testdata/`): every block of rules or a locale, settings, and ordered strings, run through a small parser of that file's format. A block that fails is listed in `Tests/Conformance/expected-failures.txt` with its line number and reason, never skipped silently.
- UTS #10 and UTS #35 themselves: each rule (contractions, discontiguous matching, implicit weights, each variable-weighting option, each setting, and each rule operator) written into tests with the section number in each test name.
- Invariants on 10,000 seeded random strings that mix scripts, combining marks, contractions, Han, and unassigned code points: `compare` agrees with comparing sort keys byte for byte, ordering is a total order (antisymmetric and transitive on sampled triples), and canonically equivalent strings compare equal at every strength below identical.

Every harness prints its pass count. Lines expected to fail for now are listed in `Tests/Conformance/expected-failures.txt`, one line number and reason per line; the harness fails if a listed line starts passing, so the list only ever shrinks.

## M0: Skeleton, data, and CI
Package `UnicodeCollation` with its one dependency, `scripts/check.sh` (swift build, swift test, regenerate tables and `git diff --exit-code`), `.github/workflows/ci.yml` on `ubuntu-latest` and `macos-latest`, the vendored files with `SOURCE.md`, the table generator for the DUCET, and the harnesses for the two UCA test files. Check that a fresh build of the tables stays under 1 GB of compiler memory.
Done when: `scripts/check.sh` passes locally and on CI, and `STATUS.md` records the starting pass counts.

## M1: Collation elements
Turning NFD text into collation elements (UTS #10 section 7.2 and 7.3): the longest-match rule for contractions, discontiguous contractions with blocked and unblocked non-starters (S2.1.1 to S2.1.3), and implicit weights for code points without a mapping (section 10.1: the Han core and other Han ranges, Tangut, Nushu, Khitan Small Script, and unassigned code points).
Done when: section-numbered tests cover each rule, and a test checks the collation elements of every `allkeys.txt` entry against the file.

## M2: Sort keys and non-ignorable comparison
Sort keys (section 7.3 and 7.4) with level separators for strengths one to three, the identical level as a fourth key from the NFD code points, and incremental comparison that stops at the first difference.
Done when: every line of `CollationTest_NON_IGNORABLE_SHORT.txt` passes and the invariants hold.

## M3: Variable weighting
The shifted, blanked, and shift-trimmed options (section 4) with the variable top set by `maxVariable` (space, punct, symbol, or currency).
Done when: every line of `CollationTest_SHIFTED_SHORT.txt` passes, `expected-failures.txt` holds no line of either UCA file, and tests cover blanked and shift-trimmed.

## M4: CLDR root collation
The CLDR root collation from `allkeys_CLDR.txt`, with its differences from the DUCET (UTS #35 part 5, "Root Collation"), as the default for `Collator()`; the DUCET stays available as a setting.
Done when: every line of both CLDR conformance files passes.

## M5: Settings
Strength (primary to identical), backwards secondary, case level, case first (upper, lower, or off), numeric ordering of decimal digit runs, and script and group reordering (UTS #35 part 5, "Setting Options"), each settable in code and from a locale identifier.
Done when: section-numbered tests cover each setting, and every `collationtest.txt` block that uses only the root collation and these settings passes.

## M6: Tailoring rules
A parser and builder for the LDML rule syntax (UTS #35 part 5, "Collation Tailorings"): resets, the operators `<`, `<<`, `<<<`, `<<<<`, and `=` with their starred list forms, `[before 1]` to `[before 3]`, expansions with `/`, prefixes with `|`, quoting and escapes, `[import]`, settings inside rules, and `[suppressContractions]` and `[optimize]`. Tailored strings get weights between their neighbors as the spec describes, with canonical closure so that canonically equivalent strings stay equal.
Done when: section-numbered tests cover each operator and option, and every `collationtest.txt` block written as rules passes or is listed with a reason.

## M7: CLDR locale tailorings
Every locale and collation type in CLDR's `common/collation/` (standard, phonebook, traditional, pinyin, stroke, zhuyin, unihan, search, and the rest), generated into tables and chosen by locale identifier with CLDR's fallback (for example, `de-AT` to `de` to root, and `-u-co-phonebk` to the `phonebook` type).
Done when: every `collationtest.txt` block for a locale passes or is listed with a reason, `expected-failures.txt` is empty, and a test builds every CLDR locale and type without an error.

## M8: Performance
A benchmark (sort 1,000,000 seeded strings in several scripts, and build their sort keys, with the root collation and with `de`, `ja`, and `zh-u-co-pinyin`) with a quick mode in `scripts/check.sh` and the numbers in `docs/PERF.md`. Text in the Latin-1 range takes a fast path. A scaling test in quick mode checks that 4 times the input takes less than 8 times the time.
Done when: the benchmark and the scaling test run in `scripts/check.sh`, and `docs/PERF.md` records the numbers.

## M9: Documentation and 0.1.0
README API guide with examples verified against the real API by a test, `CHANGELOG.md`, and tag `v0.1.0`.
Done when: the tag is pushed on a commit whose CI is green on both platforms. Then list "Move to BITS-Freeware" under Needs the Maintainer.
