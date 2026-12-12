# Performance

Numbers for the M8 benchmark and scaling test, recorded from
`scripts/check.sh`'s quick mode and the on-demand full benchmark, plus
the M10 step 5 release-mode numbers. The benchmark sorts seeded strings
(several scripts: Latin, Cyrillic, Han, combining marks, Tangut/Nushu,
unassigned) and builds their sort keys with the root collation and with
the `de`, `ja`, and `zh-u-co-pinyin` tailorings.

Machine: Apple M6, macOS 27.2.1, Swift 6.4.2.

## Quick mode (100,000 strings, `scripts/check.sh`, debug build)

Debug numbers are not release numbers; the release build is several
times faster.

| Collation        | Time for 100,000 strings |
|------------------|--------------------------|
| root             | 26.2s                    |
| de               | 17.9s                    |
| ja               | 16.7s                    |
| zh-u-co-pinyin   | 16.6s                    |

Scaling test (root collation, 4× the input): base 25,000 strings = 6.9s,
4× (100,000) = 26.1s, ratio 3.78 — under the 8× bound, so the sort-key
build scales sub-linearly over this range.

## Release mode (1,000,000 strings, measured — M10 step 5)

Measured with a release-built (`swift build -c release`, `-O`) benchmark
executable linking `libUnicodeCollation.a`, each collation run separately
over the full 1,000,000 seeded strings. These are real measurements, not
estimates.

| Collation        | Time for 1,000,000 strings |
|------------------|----------------------------|
| root             | 3.85s                      |
| de               | 3.81s                      |
| ja               | 3.84s                      |
| zh-u-co-pinyin   | 3.88s                      |

### Foundation comparison (macOS reference point)

The same 1,000,000 strings sorted with Foundation's locale-aware
`String.compare(_:options:range:locale:)` for the same locales, on the
same Mac:

| Locale           | Foundation time | Library time | Library / Foundation |
|------------------|-----------------|--------------|----------------------|
| en (root)        | 14.05s          | 3.85s        | 0.27x                |
| de               | 14.00s          | 3.81s        | 0.27x                |
| ja               | 14.65s          | 3.84s        | 0.26x                |
| zh               | 15.33s          | 3.88s        | 0.25x                |

The root collation's full sort of 1,000,000 strings takes 0.27x the time
of Foundation's locale-aware sort of the same strings — well under the
ROADMAP's three-times bound.

## Fast paths

- Text already in NFD (the common case for Latin-1 and precomposed input)
  skips the full normalization: `collationElements` checks
  `UnicodeNormalization.isNormalized(string, to: .nfd)` first, whose
  quick-check fast path makes pure-ASCII and already-decomposed text cheap.
- The tailoring's per-scalar root fallback looks the scalar up directly
  (already NFD) instead of calling the string-level root collation, which
  would re-normalize per scalar.
- `[before N]` placement uses a used-primaries `Set` (O(1) per probe)
  instead of scanning or rebuilding the level index.
- The clamp's next-weight lookup binary-searches the sorted level index.