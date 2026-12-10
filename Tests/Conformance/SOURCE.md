# Vendored Data Sources

Every file in this directory is vendored from upstream, unmodified except
where a commit says otherwise. All are under the Unicode License v3
(https://www.unicode.org/license.txt, as referenced by
https://www.unicode.org/copyright.html).

## Collation data (Unicode 18.0.0)

- `allkeys.txt` — the Default Unicode Collation Element Table (DUCET),
  UTS #10 section 6. Fetched 2026-12-10 from
  https://www.unicode.org/Public/UCA/latest/allkeys.txt (the `latest`
  directory serves UCA 18.0.0, per its ReadMe.txt).
- `UnicodeData.txt` — the Unicode character database, used only for the
  canonical combining classes (field 3), which the DUCET does not carry.
  The generator turns the combining marks with a non-zero class into the
  set of code points a contraction may skip across (UTS #10 section 7.2,
  S2.1). Fetched 2026-12-10 from
  https://www.unicode.org/Public/18.0.0/ucd/UnicodeData.txt.

## UCA conformance tests (Unicode 18.0.0)

From https://www.unicode.org/Public/UCA/latest/CollationTest.zip,
fetched 2026-12-10:

- `CollationTest_NON_IGNORABLE_SHORT.txt` — 212,076 lines.
- `CollationTest_SHIFTED_SHORT.txt` — 212,076 lines.

Each line is a sequence of hex code points; each line must compare less
than or equal to the next under the stated weighting, as the file header
and UTS #10 section 9 describe.

## Normalization dependency

`swift-unicode-normalization` is pinned at `exact: "0.1.1"`
(https://github.com/BITS-Freeware/swift-unicode-normalization), which
implements Unicode 18.0.0. The collation data above is also Unicode
18.0.0; per `docs/decisions/0001-depend-on-swift-unicode-normalization.md`
the two versions must stay equal.

## Planned additions (later milestones)

- CLDR root collation (`allkeys_CLDR.txt`) and CLDR tailoring rules
  (`common/collation/*.xml`), M4 and M7.
- ICU `collationtest.txt`, M5 onward.