# 0001: Depend on swift-unicode-normalization

## Context

The Unicode Collation Algorithm starts by converting each string to NFD (UTS #10 section 7.1, step S1.1), and its conformance files assume NFD from the same Unicode version as the collation data. Foundation's normalization follows each platform's own Unicode version and differs between macOS and Linux, and the standard library's normalization is internal. `swift-unicode-normalization` (BITS-Freeware, MIT) implements UAX #15 for Unicode 18.0.0 with no dependencies, passes every line of `NormalizationTest.txt`, and gives the same results on every platform. Writing a second normalizer here would duplicate it and could drift from it.

## Decision

`UnicodeCollation` depends on `https://github.com/BITS-Freeware/swift-unicode-normalization`, pinned with `exact: "0.1.1"` (Unicode 18.0.0), and uses it for every NFD conversion. It is the only dependency. `Tests/Conformance/SOURCE.md` records the pinned version and the Unicode version it implements next to the Unicode version of the collation data, and the two must be equal.

## Consequences

- A bug found in normalization is fixed in swift-unicode-normalization with a new tag, not worked around here; then the pin here moves to that tag.
- A move to a later Unicode version updates both libraries together, normalization first.
- The package resolves one dependency from GitHub, so `Package.resolved` is committed.
