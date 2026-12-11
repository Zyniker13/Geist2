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
CLDR_COLLATION_DIR = os.path.join(REPO, "Tests", "Conformance", "cldr-collation")
OUT = os.path.join(REPO, "Sources", "UnicodeCollation", "GeneratedDUCET.swift")
OUT_LOCALES = os.path.join(REPO, "Sources", "UnicodeCollation", "GeneratedCLDRLocales.swift")

# BCP-47 collation-type aliases (common/bcp47/collation.xml): the short
# form used in a locale identifier maps to the long form CLDR files use.
COLLATION_TYPE_ALIASES = {
    "phonebk": "phonebook",
    "trad": "traditional",
    "dict": "dictionary",
}

COLLATION_TAG = re.compile(r"<collation\s+([^>]*?)>(.*?)</collation\s*>", re.S)
COLLATION_TYPE_ATTR = re.compile(r"type\s*=\s*['\"]([^'\"]+)['\"]")
CR_CDATA = re.compile(r"<cr>\s*<!\[CDATA\[(.*?)\]\]>\s*</cr>", re.S)
IMPORT_RULE = re.compile(r"\[import\s+([^\]]+)\]")


def parse_cldr_collation_file(path):
    """Parse one CLDR collation XML into {(locale, type): rule text}. The
    locale is the file's base name (de_AT); the type is normalised through
    the BCP-47 alias table."""
    locale = os.path.basename(path)[:-len(".xml")]
    with open(path, encoding="utf-8") as f:
        text = f.read()
    out = {}
    for m in COLLATION_TAG.finditer(text):
        attrs, body = m.group(1), m.group(2)
        tm = COLLATION_TYPE_ATTR.search(attrs)
        if not tm:
            continue
        ctype = tm.group(1).lower()
        ctype = COLLATION_TYPE_ALIASES.get(ctype, ctype)
        cr = CR_CDATA.search(body)
        if cr:
            out[(locale, ctype)] = cr.group(1)
    return out


def load_cldr_collation_tables():
    """Load every vendored CLDR collation file into {(locale, type): rules}."""
    tables = {}
    if not os.path.isdir(CLDR_COLLATION_DIR):
        return tables
    for name in sorted(os.listdir(CLDR_COLLATION_DIR)):
        if name.endswith(".xml"):
            tables.update(parse_cldr_collation_file(os.path.join(CLDR_COLLATION_DIR, name)))
    return tables


def resolve_import(target, tables):
    """Resolve an [import target] to (locale, type), or None. The target is
    a locale identifier with an optional -u-co-<type> or @collation=<type>
    extension."""
    target = target.strip()
    ctype = "standard"
    tm = re.search(r"-u-co-([A-Za-z]+)", target, re.I)
    if tm:
        ctype = tm.group(1).lower()
    elif "@" in target:
        for kv in target.split("@", 1)[1].split(";"):
            k, _, v = kv.partition("=")
            if k.strip().lower() == "collation":
                ctype = v.strip().lower()
    ctype = COLLATION_TYPE_ALIASES.get(ctype, ctype)
    loc = re.sub(r"(-u-.*)|(@.*)$", "", target, flags=re.I).strip()
    return lookup_cldr_tables(tables, loc, ctype)


def _normalized_cldr_index(tables):
    """Map (lowercased locale with - as _, type) -> the table's original
    (locale, type) key, so lookup is case- and separator-insensitive."""
    index = {}
    for (locale, ctype) in tables:
        norm = locale.lower().replace("-", "_")
        index[(norm, ctype)] = (locale, ctype)
    return index


def lookup_cldr_tables(tables, locale, ctype):
    """CLDR fallback: try the locale, then strip subtags right to left
    (de_AT -> de -> root), for the given collation type. Matching is
    case- and separator-insensitive (fr-CA finds fr_CA)."""
    index = _normalized_cldr_index(tables)
    parts = locale.strip().lower().replace("-", "_").split("_")
    while parts:
        cand = "_".join(parts)
        if (cand, ctype) in index:
            return index[(cand, ctype)]
        parts = parts[:-1]
    if ("root", ctype) in index:
        return index[("root", ctype)]
    return None


def resolve_cldr_rules(locale, ctype, tables, seen=None):
    """Resolve the rule text for (locale, ctype), expanding [import] rules
    first (an import is itself resolved with the same fallback) and then
    appending the locale's own rules. Returns the concatenated rule text,
    or None when nothing resolves. `seen` guards import cycles."""
    if seen is None:
        seen = set()
    key = (locale, ctype)
    if key in seen:
        return ""
    seen = seen | {key}
    found = lookup_cldr_tables(tables, locale, ctype)
    own = tables.get(found, "") if found else ""
    parts = []
    # Expand imports in place: an [import X] line is replaced by X's
    # resolved rules; other lines are kept as-is.
    for line in own.splitlines():
        stripped = line.strip()
        m = IMPORT_RULE.match(stripped)
        if m and not stripped.startswith("#"):
            target = m.group(1).strip()
            resolved = resolve_import(target, tables)
            if resolved:
                sub = resolve_cldr_rules(resolved[0], resolved[1], tables, seen)
                if sub:
                    parts.append(sub)
            continue
        parts.append(line)
    return "\n".join(parts)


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


def _hex_bytes(text: str) -> str:
    """UTF-8 encode `text` and pack each byte as 2 hex digits."""
    return "".join(f"{b:02X}" for b in text.encode("utf-8"))


def write_cldr_locale_tables() -> int:
    """Resolve every (locale, type) CLDR collation pair's rules (expanding
    [import]) and write them to GeneratedCLDRLocales.swift as one packed
    string literal decoded at first use. Returns the number of tailorings.

    Each record is localeLen(2 hex) typeLen(2 hex) ruleLen(4 hex) — all
    three lengths in UTF-8 BYTES — then the locale, type, and rule text
    as UTF-8 bytes packed 2 hex per byte."""
    tables = load_cldr_collation_tables()
    if not tables:
        sys.exit("no CLDR collation files found in " + CLDR_COLLATION_DIR)
    resolved = []
    for (locale, ctype) in sorted(tables):
        rules = resolve_cldr_rules(locale, ctype, tables)
        if rules is None:
            continue
        resolved.append((locale, ctype, rules))
    blob_parts = []
    for (locale, ctype, rules) in resolved:
        loc_hex = _hex_bytes(locale)
        type_hex = _hex_bytes(ctype)
        rule_hex = _hex_bytes(rules)
        blob_parts.append(f"{len(locale.encode('utf-8')):04X}"
                          f"{len(ctype.encode('utf-8')):04X}"
                          f"{len(rules.encode('utf-8')):08X}")
        blob_parts.append(loc_hex)
        blob_parts.append(type_hex)
        blob_parts.append(rule_hex)
    blob = "".join(blob_parts)
    source = f"""// Generated by scripts/generate-collation-tables.py from the vendored
// CLDR common/collation/*.xml locale tailorings. Do not edit; regenerate
// instead.
//
// The data lives in one string literal decoded at first use: large typed
// literals take the compiler past its memory budget on Linux CI. Each
// record is localeLen(2 hex) typeLen(2 hex) ruleLen(4 hex) — all three
// lengths in UTF-8 bytes — then the locale, type, and rule text as UTF-8
// bytes packed 2 hex per byte.

public enum CLDRLocalesData: Sendable {{
    /// Packed locale tailorings, decoded at first use.
    static let recordsHex = "{blob}"
}}
"""
    with open(OUT_LOCALES, "w", encoding="utf-8") as f:
        f.write(source)
    return len(resolved)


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

    # M7: the CLDR locale collation tailorings. Resolve every (locale,
    # type) pair's rules (expanding [import]) and emit them as a packed
    # string literal decoded at first use, like the DUCET tables.
    locale_count = write_cldr_locale_tables()
    print(f"wrote {OUT_LOCALES}: {locale_count} locale tailorings")
    return 0


if __name__ == "__main__":
    sys.exit(main())