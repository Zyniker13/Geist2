#!/usr/bin/env python3
"""Generate the DUCET collation-element tables from allkeys.txt.

Output: Sources/UnicodeCollation/GeneratedDUCET.swift, with the data as
one string literal decoded at first use (large typed literals blow up
the compiler's memory on Linux CI). Run from the repository root:

    python3 scripts/generate-collation-tables.py
"""

import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ALLKEYS = os.path.join(REPO, "Tests", "Conformance", "allkeys.txt")
ALLKEYS_CLDR = os.path.join(REPO, "Tests", "Conformance", "allkeys_CLDR.txt")
UNICODEDATA = os.path.join(REPO, "Tests", "Conformance", "UnicodeData.txt")
PROPLIST = os.path.join(REPO, "Tests", "Conformance", "PropList.txt")
OUT = os.path.join(REPO, "Sources", "UnicodeCollation", "GeneratedDUCET.swift")

ENTRY = re.compile(r"^([0-9A-F ]+?)\s*;\s*((?:\[[\.\*!]?[0-9A-F]{4}\.[0-9A-F]{4}\.[0-9A-F]{4}\])+)\s*(?:#.*)?$")
GROUP = re.compile("\\[([\\.\\*!]?)([0-9A-F]{4})\\.([0-9A-F]{4})\\.([0-9A-F]{4})\\]")
RANGE = re.compile(r"^@implicitweights\s+([0-9A-F]+)\.\.([0-9A-F]+);\s*([0-9A-F]+)")


def parse_allkeys(path: str):
    """Parse an allkeys file into (entries, implicit, version). entries is
    a list of (cps, groups) where groups is a list of
    (marker, primary, secondary, tertiary)."""
    entries = []
    implicit = []
    version = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("@version"):
                version = line.split()[1]
                continue
            if line.startswith("@implicitweights"):
                m = RANGE.match(line)
                if not m:
                    sys.exit(f"unparsed implicitweights line: {line!r}")
                implicit.append((int(m.group(1), 16), int(m.group(2), 16),
                                 int(m.group(3), 16)))
                continue
            if line.startswith("#") or not line.strip():
                continue
            m = ENTRY.match(line)
            if not m:
                sys.exit(f"unparsed allkeys line: {line!r}")
            cps = [int(tok, 16) for tok in m.group(1).split()]
            groups = []
            for g in GROUP.finditer(m.group(2)):
                marker = g.group(1)  # "." regular, "*" variable, "!" non-starter
                groups.append((marker,
                               int(g.group(2), 16), int(g.group(3), 16),
                               int(g.group(4), 16)))
            entries.append((cps, groups))
    return entries, implicit, version


def pack_weights(entries) -> str:
    """Pack entries into the weights hex blob. Each entry: 2 length hex,
    2 group-count hex, the key code points (6 hex each), then per group:
    2 flag hex + 4+4+4 weight hex."""
    parts = []
    flags = {".": 0, "*": 1, "!": 2}
    for (cps, groups) in entries:
        key = "".join(f"{cp:06X}" for cp in cps)
        body = "".join(
            f"{flags[marker]:02X}{p:04X}{s:04X}{t:04X}"
            for (marker, p, s, t) in groups
        )
        parts.append(f"{len(cps):02X}{len(groups):02X}{key}{body}")
    return "".join(parts)


def main() -> int:
    entries, implicit, version = parse_allkeys(ALLKEYS)
    if version != "18.0.0":
        sys.exit(f"expected allkeys version 18.0.0, got {version!r}")
    weights_blob = pack_weights(entries)

    # The CLDR root collation (allkeys_CLDR.txt) reorders some entries
    # against the DUCET; it is generated the same way into its own blob.
    cldr_entries, _cldr_implicit, cldr_version = parse_allkeys(ALLKEYS_CLDR)
    if cldr_version != "18.0.0":
        sys.exit(f"expected allkeys_CLDR version 18.0.0, got {cldr_version!r}")
    cldr_weights_blob = pack_weights(cldr_entries)

    # Han implicit-weight ranges (UTS #10 section 10.1.3, Table 16).
    # The Unified_Ideograph property (PropList.txt) gives the code
    # points; the core Han blocks (CJK Unified Ideographs 4E00..9FFF and
    # CJK Compatibility Ideographs F900..FAFF) use AAAA = 0xFB40 +
    # (CP >> 15), and all other unified ideographs use AAAA = 0xFB80 +
    # (CP >> 15); both use BBBB = (CP & 0x7FFF) | 0x8000. AAAA changes
    # every 0x8000 code points, so each range is split where AAAA is
    # constant. Each range is packed with a kind: 1 = Han core, 2 = Han
    # other.
    core_blocks = [(0x4E00, 0x9FFF), (0xF900, 0xFAFF)]

    def in_core(cp: int) -> bool:
        return any(lo <= cp <= hi for (lo, hi) in core_blocks)

    uid_ranges = []
    with open(PROPLIST, encoding="utf-8") as f:
        for line in f:
            if line.startswith("#") or ";" not in line:
                continue
            if "Unified_Ideograph" not in line:
                continue
            key = line.split(";", 1)[0].strip()
            if ".." in key:
                lo, hi = key.split("..")
                uid_ranges.append((int(lo, 16), int(hi, 16)))
            else:
                cp = int(key, 16)
                uid_ranges.append((cp, cp))

    uid_ranges.sort()
    merged = []
    for (lo, hi) in uid_ranges:
        if merged and lo <= merged[-1][1] + 1:
            merged[-1] = (merged[-1][0], max(merged[-1][1], hi))
        else:
            merged.append((lo, hi))

    han_ranges = []  # (start, end, kind)
    for (lo, hi) in merged:
        cp = lo
        while cp <= hi:
            core = in_core(cp)
            run_start = cp
            while cp <= hi and in_core(cp) == core:
                cp += 1
            run_end = cp - 1
            a = run_start
            while a <= run_end:
                b = min(run_end, (a | 0x7FFF))
                han_ranges.append((a, b, 1 if core else 2))
                a = b + 1

    # Implicit-weight ranges (UTS #10 section 10.1.3). Each range is
    # packed as 6 hex start + 6 hex end + 4 hex AAAA weight + 6 hex
    # base + 2 hex kind. The kind says how the runtime computes the
    # pair: 0 = family (AAAA is the weight, BBBB = (CP - base) | 0x8000,
    # the base is the smallest start among ranges sharing the weight so
    # a script family orders its code points across all its ranges);
    # 1 = Han core (AAAA = 0xFB40 + (CP >> 15), BBBB = (CP & 0x7FFF) |
    # 0x8000); 2 = Han other (AAAA = 0xFB80 + (CP >> 15), same BBBB).
    base_by_weight: dict[int, int] = {}
    for (start, _end, w) in implicit:
        if w not in base_by_weight or start < base_by_weight[w]:
            base_by_weight[w] = start
    range_parts = []
    for (start, end, w) in implicit:
        range_parts.append(f"{start:06X}{end:06X}{w:04X}{base_by_weight[w]:06X}00")
    for (start, end, kind) in han_ranges:
        range_parts.append(f"{start:06X}{end:06X}0000000000{kind:02X}")
    range_blob = "".join(range_parts)

    # Non-starters: code points whose canonical combining class is
    # non-zero (UTS #10 section 7.2, D33). Packed as 6-hex code point +
    # 2-hex canonical combining class, so the blocking-context rule
    # (ccc(B) >= ccc(C2), D34) can be evaluated at run time.
    nonStarters = []
    with open(UNICODEDATA, encoding="utf-8") as f:
        for line in f:
            fields = line.split(";")
            if len(fields) < 4:
                continue
            try:
                cp = int(fields[0], 16)
                ccc = int(fields[3])
            except ValueError:
                continue
            if ccc > 0:
                nonStarters.append((cp, ccc))
    nonStarter_blob = "".join(f"{cp:06X}{ccc:02X}" for (cp, ccc) in sorted(nonStarters))

    source = f"""// Generated by scripts/generate-collation-tables.py from allkeys.txt
// (Unicode 18.0.0). Do not edit; regenerate instead.
//
// The data lives in string literals and is decoded at first use: large
// typed literals take the compiler past its memory budget on Linux CI.

public enum DUCETData: Sendable {{
    /// Packed entries: 6 hex digits code point + 4+4+4 hex digits
    /// primary, secondary, tertiary weight, concatenated.
    static let weightsHex = "{weights_blob}"

    /// Packed entries of the CLDR root collation (allkeys_CLDR.txt),
    /// same layout as `weightsHex`.
    static let cldrWeightsHex = "{cldr_weights_blob}"

    /// Packed implicit-weight ranges: 6+6 hex digits start, end +
    /// 4 hex digits weight, concatenated.
    static let rangesHex = "{range_blob}"

    /// Packed non-starters: 6 hex digits code point + 2 hex digits
    /// canonical combining class, concatenated. A contraction may skip
    /// across these between its members when they are unblocked (UTS
    /// #10 section 7.2, S2.1, D33, D34).
    static let nonStartersHex = "{nonStarter_blob}"
}}
"""
    with open(OUT, "w", encoding="utf-8") as f:
        f.write(source)
    print(f"wrote {OUT}: {len(entries)} entries, {len(implicit)} ranges, {len(cldr_entries)} CLDR entries")
    return 0


if __name__ == "__main__":
    sys.exit(main())