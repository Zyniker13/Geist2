import Foundation

/// A parsed ICU `collationtest.txt` (ROADMAP M5/M6/M7). The file is a
/// sequence of blocks:
/// - `@ rules` or `@ locale <tag>` selects the collation (M6/M7);
/// - `% <attribute>=<value>` sets a collation attribute;
/// - `* compare` starts a section of `= string` (equal) and
///   `<N string` (less than at level N) lines, each compared against
///   the previous string in the section.
struct CollationTest {
    /// One `* compare` section.
    struct Section {
        /// The attribute settings in effect for this section.
        var attributes: [String: String]
        /// The comparison lines: (relation, level, text, hadSurrogate).
        /// relation is "=" or "<"; level is nil for "=" and "<" without a
        /// level; hadSurrogate is true when the line's escapes included a
        /// surrogate code point, which a Swift `String` cannot hold.
        var lines: [(relation: String, level: Int?, text: String, hadSurrogate: Bool)]
        /// The line number (1-based) of the `* compare` that opened the
        /// section, for expected-failures reporting.
        var lineNumber: Int
        /// true when the section's collator was built with `@ rules`
        /// (tailoring) or `@ locale`; those need M6/M7 and are skipped
        /// by the M5 harness.
        var usesTailoringOrLocale: Bool
        /// The `@ rules` block's rule text (the lines between the
        /// `@ rules` header and the next `@`/`* compare`), or nil when
        /// the block is not a rules block. M6 parses and applies it.
        var rulesText: String?
        /// The `@ locale <tag>` identifier when the block is a locale
        /// block, or nil otherwise. M7 resolves it to CLDR tailorings.
        var localeIdentifier: String?
    }

    let sections: [Section]

    static func load(_ name: String) throws -> CollationTest {
        let url = conformanceURL(name)
        let text = try String(contentsOf: url, encoding: .utf8)
        var sections: [Section] = []
        var attributes: [String: String] = [:]
        var current: [(String, Int?, String, Bool)] = []
        var sectionLine = 0
        var inCompare = false
        var usesTailoringOrLocale = false
        var rulesText: String?
        var localeIdentifier: String?

        func flush() {
            if inCompare {
                sections.append(Section(attributes: attributes,
                                        lines: current.map { (relation: $0.0, level: $0.1, text: $0.2, hadSurrogate: $0.3) },
                                        lineNumber: sectionLine,
                                        usesTailoringOrLocale: usesTailoringOrLocale,
                                        rulesText: rulesText,
                                        localeIdentifier: localeIdentifier))
                current = []
                inCompare = false
            }
        }

        for (number, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            var line = raw
            // Strip a trailing comment (a `#` not inside an escape).
            if let hash = line.firstIndex(of: "#") {
                line = line[line.startIndex..<hash]
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if trimmed.hasPrefix("@ ") {
                flush()
                attributes = [:]
                let isRules = trimmed.hasPrefix("@ rules")
                usesTailoringOrLocale = isRules || trimmed.hasPrefix("@ locale")
                rulesText = isRules ? "" : nil
                if trimmed.hasPrefix("@ locale") {
                    localeIdentifier = String(trimmed.dropFirst("@ locale".count))
                        .trimmingCharacters(in: .whitespaces)
                } else {
                    localeIdentifier = nil
                }
                continue
            }
            if trimmed.hasPrefix("% ") {
                flush()
                let assignment = trimmed.dropFirst(2)
                if let eq = assignment.firstIndex(of: "=") {
                    let key = String(assignment[assignment.startIndex..<eq])
                        .trimmingCharacters(in: .whitespaces)
                    let value = String(assignment[assignment.index(after: eq)...])
                        .trimmingCharacters(in: .whitespaces)
                    attributes[key] = value
                } else {
                    // A space-separated setting like "% reorder Hani Zzzz":
                    // the key is the first word, the value the rest.
                    let words = assignment.split(separator: " ", maxSplits: 1)
                    if let key = words.first {
                        let keyName = String(key)
                        let value = words.count > 1 ? String(words[1]) : "on"
                        attributes[keyName] = value
                    }
                }
                continue
            }
            if trimmed.hasPrefix("* compare") {
                flush()
                inCompare = true
                sectionLine = number + 1
                // The rules block's text is complete, but the section is
                // not created until this compare section ends (at the
                // next header), so keep rulesText for the flush. The
                // accumulation guard below stops adding to it once
                // inCompare is true.
                continue
            }
            // Accumulate the rules block's text until the next header.
            if rulesText != nil && !inCompare {
                rulesText! += line + "\n"
                continue
            }
            if inCompare {
                // A comparison line: "= text" or "<N text" or "< text".
                if trimmed.hasPrefix("=") {
                    let body = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                    let (text, surrogate) = unescape(body)
                    current.append(("=", nil, text, surrogate))
                } else if trimmed.hasPrefix("<") {
                    var rest = trimmed.dropFirst()
                    var level: Int?
                    if let first = rest.first, first.isNumber {
                        level = Int(String(first))
                        rest = rest.dropFirst()
                    }
                    let body = String(rest).trimmingCharacters(in: .whitespaces)
                    let (text, surrogate) = unescape(body)
                    current.append(("<", level, text, surrogate))
                }
            }
        }
        flush()
        return CollationTest(sections: sections)
    }

    private static func conformanceURL(_ name: String) -> URL {
        let here = URL(fileURLWithPath: #filePath)
        let root = here.deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return root.appendingPathComponent("Tests/Conformance/\(name)")
    }
}

/// Expand the `\xNN`, `\uNNNN`, and `\UNNNGGGG` escapes ICU uses.
/// Returns the expanded string and whether any escape was a surrogate
/// code point (U+D800..U+DFFF), which a Swift `String` cannot hold.
func unescape(_ s: String) -> (String, Bool) {
    var result = ""
    var hadSurrogate = false
    var iterator = s.makeIterator()
    while let ch = iterator.next() {
        guard ch == "\\", let next = iterator.next() else {
            result.append(ch)
            continue
        }
        switch next {
        case "x":
            var hex = ""
            for _ in 0..<2 { if let h = iterator.next(), h.isHexDigit { hex.append(h) } }
            if let v = UInt8(hex, radix: 16) { result.unicodeScalars.append(Unicode.Scalar(v)) }
        case "u":
            var hex = ""
            for _ in 0..<4 { if let h = iterator.next(), h.isHexDigit { hex.append(h) } }
            if let v = UInt32(hex, radix: 16) {
                if v >= 0xD800 && v <= 0xDFFF { hadSurrogate = true }
                if let scalar = Unicode.Scalar(v) { result.unicodeScalars.append(scalar) }
            }
        case "U":
            var hex = ""
            // \U takes eight hex digits (the Java-style \UXXXXXXXX
            // escape); \u takes four.
            for _ in 0..<8 { if let h = iterator.next(), h.isHexDigit { hex.append(h) } }
            if let v = UInt32(hex, radix: 16) {
                if v >= 0xD800 && v <= 0xDFFF { hadSurrogate = true }
                if let scalar = Unicode.Scalar(v) { result.unicodeScalars.append(scalar) }
            }
        default:
            result.append(next)
        }
    }
    return (result, hadSurrogate)
}