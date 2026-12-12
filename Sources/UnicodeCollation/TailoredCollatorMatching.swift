/// The tailoring builder's string matching: turning a string into
/// collation elements under the working table, with the longest-match
/// rule, discontiguous contractions over unblocked non-starters (UTS #10
/// section 7.2, S2.1), prefix (context-before) mappings, and the root
/// collation fallback. Split out of `TailoredCollator` so each source
/// file stays under 400 lines (ROADMAP M10 step 6).

import UnicodeNormalization

extension TailoredCollator {
    /// The collation elements of a string under this tailoring, for the
    /// sort-key builder. The input is normalized to NFD first (UTS #10
    /// section 7.1), then matched against the working table with the
    /// longest-match rule; code points with no entry fall back to the
    /// root collation's implicit weights.
    public func collationElements(_ string: String) -> [CollationElement] {
        let nfd = UnicodeNormalization.normalize(string, to: .nfd)
        let scalars = nfd.unicodeScalars.map { UInt32($0.value) }
        var elements: [CollationElement] = []
        // Positions consumed by a discontiguous contraction's later key
        // members (UTS #10 section 7.2, S2.1): the skipped non-starters
        // between them are matched on their own as the scan continues.
        var consumed = Set<Int>()
        var i = 0
        while i < scalars.count {
            if consumed.contains(i) {
                i += 1
                continue
            }
            // A prefix (context-before) mapping matches first (UTS #35
            // part 5, "Context-Sensitive Mappings"): the relation string
            // is mapped when the text already consumed before this
            // position ends with the rule's prefix. Longest relation-key
            // match wins; the prefix is matched against the consumed text.
            if let (quads, length) = matchPrefix(scalars, at: i) {
                for q in quads {
                    elements.append(CollationElement(primary: q.primary,
                                                     secondary: q.secondary,
                                                     tertiary: q.tertiary,
                                                     quaternary: q.quaternary,
                                                     isVariable: false,
                                                     scalars: Array(scalars[i..<(i + length)])))
                }
                i += length
                continue
            }
            // Longest contraction match first, contiguous then
            // discontiguous (UTS #10 section 7.2, S2.1). A match must
            // not reuse a code point an earlier match already consumed
            // (block 211: the second macron must not contract with the
            // dot above the first match already took).
            if let match = longestTailoredContraction(scalars, from: i, consumed: consumed) {
                let identity = identitySources[match.key] ?? match.key
                for q in match.quads {
                    elements.append(CollationElement(primary: q.primary,
                                                     secondary: q.secondary,
                                                     tertiary: q.tertiary,
                                                     quaternary: q.quaternary,
                                                     isVariable: false,
                                                     scalars: identity))
                }
                // A discontiguous match consumes the key's members but
                // not the non-starters skipped between them; those are
                // matched on their own as the scan continues.
                consumed.formUnion(match.consumed)
                i += 1
                continue
            }
            if let quads = singles[scalars[i]] {
                // A tailored key collates identically to its identity
                // source (UTS #35 part 5, "Tailored Strings"): emit the
                // source's code points so the identical level matches.
                let identity = identitySources[Array(scalars[i..<(i + 1)])] ?? [scalars[i]]
                for q in quads {
                    elements.append(CollationElement(primary: q.primary,
                                                     secondary: q.secondary,
                                                     tertiary: q.tertiary,
                                                     quaternary: q.quaternary,
                                                     isVariable: false,
                                                     scalars: identity))
                }
                i += 1
                continue
            }
            // No tailored entry: fall back to the root collation. Look
            // the scalar up directly (it is already NFD, so no further
            // normalization is needed) instead of calling the root's
            // string-level collationElements, which re-normalizes.
            elements.append(contentsOf: rootElements(forScalar: scalars[i], source: source))
            i += 1
        }
        return elements
    }

    /// A tailored contraction match: the matched key, its elements, and
    /// the input positions of the key's members after the first (the
    /// first member sits at the scan position). A contiguous match
    /// consumes every member; a discontiguous match consumes only the
    /// members, leaving the skipped non-starters to be matched on their
    /// own.
    fileprivate struct ContractionMatch {
        let key: [UInt32]
        let quads: [WeightQuad]
        let consumed: [Int]
        /// The position past the last consumed code point.
        let reach: Int
    }

    /// The longest tailored contraction at `start`, contiguous and
    /// discontiguous over unblocked non-starters (UTS #10 section 7.2,
    /// S2.1). A discontiguous match is only taken when the contiguous
    /// prefix before the first skip is itself a match — a tailored
    /// single or a contraction in the table — the "partial-match
    /// backout" rule that keeps `dz`+acute from matching discontiguously
    /// when `dz` is not a contraction (block 153) while `a`+ring still
    /// matches over a skipped cedilla (block 195). The longest reach
    /// wins; the loop tries longer keys first, so equal reaches keep the
    /// longer key.
    fileprivate func longestTailoredContraction(_ scalars: [UInt32], from start: Int,
                                               consumed: Set<Int>) -> ContractionMatch? {
        guard let byKey = contractions[scalars[start]] else { return nil }
        let maxLength = min(8, byKey.keys.reduce(0) { max($0, $1.count) })
        var best: ContractionMatch?
        func better(_ a: ContractionMatch, than b: ContractionMatch) -> Bool {
            a.reach > b.reach
        }
        for length in stride(from: maxLength, through: 2, by: -1) {
            // A key containing a code point `[suppressContractions]`
            // named is not matched (UTS #35 part 5, "Suppressing
            // Contractions"), so its members sort individually.
            // Contiguous match. A member that an earlier match already
            // consumed disqualifies the whole key (block 211).
            if start + length <= scalars.count {
                var membersClash = false
                for p in (start + 1)..<(start + length) where consumed.contains(p) {
                    membersClash = true
                    break
                }
                if !membersClash {
                    let key = Array(scalars[start..<(start + length)])
                    if suppressedCodePoints.isDisjoint(with: key),
                       let quads = byKey[key] {
                        let m = ContractionMatch(key: key, quads: quads,
                                                 consumed: Array((start + 1)..<(start + length)),
                                                 reach: start + length)
                        if best == nil || better(m, than: best!) { best = m }
                    }
                }
            }
            // Discontiguous match over unblocked non-starters.
            if let m = discontiguousTailoredMatch(byKey, scalars: scalars, start: start,
                                                  length: length, consumedBefore: consumed) {
                if best == nil || better(m, than: best!) { best = m }
            }
        }
        return best
    }

    /// Match a contraction key of `length` members against `scalars`
    /// starting at `start`, skipping unblocked non-starters between
    /// members (UTS #10 section 7.2, S2.1.1 to S2.1.3). The contiguous
    /// prefix before the first skip must be a valid match (a tailored
    /// single or a contraction); otherwise the discontiguous match is
    /// refused (the partial-match backout rule). Keys are iterated in
    /// sorted order so the match is deterministic regardless of Swift's
    /// per-process dictionary seed.
    fileprivate func discontiguousTailoredMatch(_ byKey: [[UInt32]: [WeightQuad]],
                                               scalars: [UInt32],
                                               start: Int,
                                               length: Int,
                                               consumedBefore: Set<Int>) -> ContractionMatch? {
        for key in byKey.keys.filter({ $0.count == length }).sorted(by: { a, b in
            var i = 0
            while i < a.count && i < b.count {
                if a[i] != b[i] { return a[i] < b[i] }
                i += 1
            }
            return a.count < b.count
        }) {
            // A key containing a code point `[suppressContractions]`
            // named is not matched (UTS #35 part 5, "Suppressing
            // Contractions").
            guard suppressedCodePoints.isDisjoint(with: key) else { continue }
            let quads = byKey[key]!
            var i = start + 1 // key[0] already matched at scalars[start]
            var member = 1
            var matchConsumed: [Int] = []
            var skipped = false
            var prefixValid = true
            var failed = false
            while member < key.count && i < scalars.count {
                // A key member must not match a code point an earlier
                // match already consumed (block 211).
                if consumedBefore.contains(i) { failed = true; break }
                if scalars[i] == key[member] {
                    if skipped && !prefixValid { failed = true; break }
                    matchConsumed.append(i)
                    member += 1
                    i += 1
                } else {
                    let cccC2 = canonicalCombiningClass(key[member])
                    let cccB = canonicalCombiningClass(scalars[i])
                    // D34/D35: only an unblocked non-starter (ccc(B) > 0
                    // and ccc(B) < ccc(C2)) may be skipped.
                    guard cccB > 0 && cccB < cccC2 else { failed = true; break }
                    if !skipped {
                        skipped = true
                        // Partial-match backout: a discontiguous match
                        // is allowed only when the contiguous prefix
                        // before the first skip is itself a match — a
                        // tailored single or a contraction. `a`+ring
                        // skips a cedilla because `[a]` is a match (block
                        // 195); `dz`+acute backs out because `[d,z]` is
                        // not a contraction (block 153).
                        prefixValid = isContiguousMatch(scalars, start: start, end: i)
                    }
                    i += 1
                }
            }
            if !failed && member == key.count {
                return ContractionMatch(key: key, quads: quads, consumed: matchConsumed,
                                        reach: (matchConsumed.max() ?? start) + 1)
            }
        }
        return nil
    }

    /// Whether the contiguous text `scalars[start..<end]` is itself a
    /// match: a single tailored code point, or a contraction in the
    /// working table. Used to gate discontiguous matches (the
    /// partial-match backout rule).
    fileprivate func isContiguousMatch(_ scalars: [UInt32], start: Int, end: Int) -> Bool {
        let key = Array(scalars[start..<end])
        if key.count == 1 {
            return singles[key[0]] != nil
        }
        return contractions[key[0]]?[key] != nil
    }

    /// Match a prefix (context-before) mapping at `i`: the longest
    /// relation key in the `prefixes` table that matches `scalars[i...]`
    /// AND whose prefix matches the end of the text already consumed
    /// (`scalars[0..<i]`). Returns the mapped elements and the relation
    /// key's length, or nil when no prefix rule applies. UTS #35 part 5,
    /// "Context-Sensitive Mappings": the prefix matches only already-
    /// consumed text, and longest match wins.
    fileprivate func matchPrefix(_ scalars: [UInt32], at i: Int) -> ([WeightQuad], Int)? {
        var best: ([WeightQuad], Int)?
        var bestKeyLength = 0
        for (key, entry) in prefixes {
            let keyLength = key.count
            guard keyLength >= 1, i + keyLength <= scalars.count else { continue }
            // The relation key must match at i.
            guard Array(scalars[i..<(i + keyLength)]) == key else { continue }
            // The prefix must match the end of the consumed text.
            let prefix = entry.prefix
            guard !prefix.isEmpty else { continue }
            let contextStart = i - prefix.count
            guard contextStart >= 0 else { continue }
            guard Array(scalars[contextStart..<i]) == prefix else { continue }
            // Longest relation-key match wins.
            if keyLength > bestKeyLength {
                best = (entry.quads, keyLength)
                bestKeyLength = keyLength
            }
        }
        return best
    }

    /// The root collation's elements for a single already-NFD scalar: its
    /// DUCET entry, or its implicit-weight pair, or the unassigned pair.
    /// This avoids the string-level normalization for the tailoring's
    /// per-scalar root fallback.
    fileprivate func rootElements(forScalar scalar: UInt32, source: CollationSource) -> [CollationElement] {
        if let entry = DUCETLookup.entry(for: scalar, source: source) {
            return entry.weights.map {
                CollationElement(primary: $0.primary, secondary: $0.secondary,
                                 tertiary: $0.tertiary, isVariable: $0.isVariable,
                                 scalars: [scalar])
            }
        }
        if let range = DUCETLookup.implicitRange(for: scalar) {
            let aaaa: UInt16
            let bbbb: UInt16
            switch range.kind {
            case 1:
                aaaa = 0xFB40 + UInt16(scalar >> 15)
                bbbb = UInt16((scalar & 0x7FFF) | 0x8000)
            case 2:
                aaaa = 0xFB80 + UInt16(scalar >> 15)
                bbbb = UInt16((scalar & 0x7FFF) | 0x8000)
            default:
                aaaa = range.weight
                bbbb = UInt16((scalar - range.base) | 0x8000)
            }
            return [
                CollationElement(primary: aaaa, secondary: 0x0020, tertiary: 0x0002,
                                 isVariable: false, scalars: [scalar]),
                CollationElement(primary: bbbb, secondary: 0, tertiary: 0,
                                 isVariable: false, scalars: [scalar]),
            ]
        }
        // Unassigned (UTS #10 section 10.1.2, Table 16): AAAA =
        // 0xFBC0 + (CP >> 15), BBBB = (CP & 0x7FFF) | 0x8000.
        return [
            CollationElement(primary: 0xFBC0 + UInt16(scalar >> 15), secondary: 0x0020,
                             tertiary: 0x0002, isVariable: false, scalars: [scalar]),
            CollationElement(primary: UInt16((scalar & 0x7FFF) | 0x8000), secondary: 0,
                             tertiary: 0, isVariable: false, scalars: [scalar]),
        ]
    }
}