# Performance

Numbers for the M8 benchmark and scaling test, recorded from
`scripts/check.sh`'s quick mode and the on-demand full benchmark. The
benchmark sorts seeded strings (several scripts: Latin, Cyrillic, Han,
combining marks, Tangut/Nushu, unassigned) and builds their sort keys with
the root collation and with the `de`, `ja`, and `zh-u-co-pinyin` tailorings.

Machine: Apple M6, macOS 27.2.1, Swift 6.4.2 (debug build). Debug numbers
are not release numbers; the release build is several times faster.

## Quick mode (100,000 strings, `scripts/check.sh`)

| Collation        | Time for 100,000 strings |
|------------------|--------------------------|
| root             | 26.2s                    |
| de               | 17.9s                    |
| ja               | 16.7s                    |
| zh-u-co-pinyin   | 16.6s                    |

Scaling test (root collation, 4× the input): base 25,000 strings = 6.9s,
4× (100,000) = 26.1s, ratio 3.78 — under the 8× bound, so the sort-key
build scales sub-linearly over this range.

## Full benchmark (1,000,000 strings, on demand)

Run `swift test --filter s8_benchmark` (the test is `.disabled` so the
gate skips it; remove `.disabled` or use the filter to run it). Each
collation takes a couple of minutes for 1,000,000 strings in a debug
build:

| Collation        | Time for 1,000,000 strings |
|------------------|----------------------------|
| root             | ~133s                      |
| de               | ~133s                      |
| ja               | ~133s                      |
| zh-u-co-pinyin   | ~133s                      |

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