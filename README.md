# swift-unicode-collation

Unicode collation for Swift that sorts the same everywhere: the Unicode Collation Algorithm (UTS #10) with the DUCET and the CLDR root collation, sort keys, every UTS #35 collation setting (strength, alternate handling, backwards secondary, case level, case first, numeric ordering, and script reordering), the LDML tailoring rule syntax, and every CLDR locale tailoring. It is held to the conformance files from Unicode, the conformance files from CLDR, and ICU's collation tests, all for one pinned Unicode version. Works on macOS, iOS, and Linux.

Status: early development. See `ROADMAP.md` and `STATUS.md`. License: MIT.

## Install

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Zyniker13/Geist2.git", from: "0.1.0"),
]
```

and add `"UnicodeCollation"` to your target's dependencies. The only
dependency is [swift-unicode-normalization](https://github.com/BITS-Freeware/swift-unicode-normalization)
(pinned `0.1.1`), used for every NFD conversion.

## Sort keys and comparison

`sortKey(_:strength:variable:source:)` builds a collation sort key;
`compare(_:_:strength:)` compares two strings. The strength selects how
many weight levels take part (UTS #10 section 7.4).

```swift
import UnicodeCollation

let key = sortKey("café", strength: .tertiary)
// A big-endian 16-bit-per-level key; level separators are 0x0000.

compare("cote", "côte", strength: .secondary)   // .orderedAscending
compare("a", "B", strength: .primary)           // .orderedAscending
```

`CollationSource` selects the table: `.ducet` (the Default Unicode
Collation Element Table) or `.cldrRoot` (the CLDR root collation).

## Settings

`CollationSettings` carries the parametric settings (UTS #35 part 5);
`Collator` applies them, and `sortKeyWithSettings`/`compareWithSettings`
are the free-function forms.

```swift
let settings = CollationSettings(strength: .primary,
                                 numericOrdering: true)
let collator = Collator(settings: settings)
collator.compare("item2", "item10")  // numeric: 2 < 10
```

`VariableWeighting` (`.nonIgnorable`, `.blanked`, `.shifted`) selects how
variable collation elements contribute (UTS #10 section 4). `caseFirst`
and `caseLevel` are accepted but not yet applied; they need the CLDR case
weights (see `STATUS.md`).

## Locale tailorings

`LocaleCollator` selects the CLDR tailorings for a locale identifier with
CLDR's fallback (`de-AT` → `de` → root; `-u-co-phonebk` → the phonebook
type; the `@collation=` keyword form), and builds a collator on the CLDR
root.

```swift
let german = LocaleCollator("de")
german.compare("o", "ö", strength: .primary)      // .orderedSame

let pinyin = LocaleCollator("zh-u-co-pinyin")
pinyin.sortKey("中")
```

## Tailoring rules

`parseTailoringRules(_:)` parses the LDML rule syntax (UTS #35 part 5)
and `TailoredCollator` applies the rules on a working weight table seeded
from a root collation.

```swift
let rules = try parseTailoringRules("&a=â &b<bz")
let tailored = TailoredCollator(rules: rules)
tailored.compare("a", "â", strength: .primary)   // .orderedSame
```

## Performance

See `docs/PERF.md` for the benchmark and scaling-test numbers. The quick
gate (`scripts/check.sh`) runs a sub-linear scaling test and a 100,000-string
benchmark over the root collation and the `de`, `ja`, and `zh-u-co-pinyin`
tailorings.