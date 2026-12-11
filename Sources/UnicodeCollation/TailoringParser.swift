/// M6: parsing LDML collation tailoring rules (UTS #35 part 5,
/// "Collation Tailorings").
///
/// The parser reads a sequence of rule chains. A chain is a reset
/// (`& string`, optionally preceded by `[before N]`-style commands)
/// followed by one or more relations. A relation is an operator (`=`,
/// `<`, `<<`, `<<<`, `<<<<`, optionally starred with `*`) applied to a
/// relation string that may carry a prefix (`| context`) and an
/// expansion (`/ ext`). Strings are sequences of code points, written
/// as literals, `\uhhhh`/`\Uhhhhhh`/`\xhh` escapes, or apostrophe-
/// quoted text. A starred relation string is a list of single code
/// points or `-`-separated ranges.

/// Parse a sequence of LDML collation tailoring rules from `source`.
/// Returns the rule chains and standalone commands in order. Throws on
/// a syntax error.
public func parseTailoringRules(_ source: String) throws -> TailoringRuleSet {
    var parser = RuleParser(scalars: Array(source.unicodeScalars))
    return try parser.parse()
}

/// A rule-syntax error.
public struct TailoringError: Error, CustomStringConvertible {
    public let description: String
    init(_ message: String) { self.description = message }
}

/// A cursor over the rule scalars.
struct RuleParser {
    let scalars: [Unicode.Scalar]
    var pos: Int = 0

    init(scalars: [Unicode.Scalar]) {
        self.scalars = scalars
    }

    var isAtEnd: Bool { pos >= scalars.count }
    func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        let i = pos + offset
        return i < scalars.count ? scalars[i] : nil
    }

    mutating func skipIgnorable() {
        while let s = peek() {
            if s == " " || s == "\t" || s == "\n" || s == "\r" {
                pos += 1
            } else if s == "\u{200E}" || s == "\u{200F}" {
                // A left-to-right or right-to-left mark (U+200E/U+200F)
                // between tokens is not rule syntax: the Arabic CLDR
                // tailorings carry them as text-direction markers, and
                // ICU strips them between tokens.
                pos += 1
            } else if s == "#" {
                // A comment runs to the end of the line.
                while let c = peek(), c != "\n" { pos += 1 }
            } else if s == "*" && peek(1) == "*" {
                // A "** test: ..." title line is not rule syntax; skip
                // it to the end of the line.
                while let c = peek(), c != "\n" { pos += 1 }
            } else {
                break
            }
        }
    }

    mutating func parse() throws -> TailoringRuleSet {
        var chains: [TailoringChain] = []
        var commands: [String] = []
        while true {
            skipIgnorable()
            if isAtEnd { break }
            guard let s = peek() else { break }
            if s == "[" {
                commands.append(try parseCommand())
                continue
            }
            if s == "@" {
                // A bare `@` is equivalent to `[backwards 2]` (ICU
                // ticket 9956): it switches the second level to backwards
                // comparison for the following rules.
                pos += 1
                commands.append("backwards 2")
                continue
            }
            guard s == "&" else {
                throw TailoringError("expected '&' at a reset position")
            }
            pos += 1
            skipIgnorable()
            // Commands may follow the `&`, before the reset string.
            var chainCommands: [String] = []
            while !isAtEnd, peek() == "[" {
                chainCommands.append(try parseCommand())
                skipIgnorable()
            }
            let reset = try parseString()
            skipIgnorable()
            var relations: [TailoringRelation] = []
            while !isAtEnd, isOperatorStart {
                relations.append(try parseRelation())
                skipIgnorable()
            }
            chains.append(TailoringChain(commands: chainCommands, reset: reset,
                                         relations: relations))
        }
        return TailoringRuleSet(chains: chains, commands: commands)
    }

    /// Parse a `[...]` command; returns its text without the brackets.
    /// Nested brackets (as in `[suppressContractions [Љ-ґ]]`) are kept.
    mutating func parseCommand() throws -> String {
        pos += 1 // consume '['
        var text = ""
        var depth = 1
        while let s = peek() {
            if s == "[" { depth += 1 }
            if s == "]" {
                depth -= 1
                if depth == 0 {
                    pos += 1
                    return text.trimmingCharacters(in: .whitespaces)
                }
            }
            text.unicodeScalars.append(s)
            pos += 1
        }
        throw TailoringError("unterminated '[' command")
    }

    /// Parse one relation: operator, then its string (starred lists use
    /// ranges), then optional prefix and expansion.
    ///
    /// The LDML syntax is `prefix | relation`: the string BEFORE the
    /// vertical bar is the pre-context (prefix), and the string AFTER it
    /// is the relation string that is mapped (UTS #35 part 5, "Context
    /// Before"; the FractionalUCA `006C | 00B7` form maps 00B7, the
    /// string after the bar, when it follows 006C). With no bar, the
    /// single string is the relation and there is no prefix.
    mutating func parseRelation() throws -> TailoringRelation {
        let (op, starred) = try parseOperator()
        skipIgnorable()
        var first: [UInt32] = []
        var ranges: [(UInt32, UInt32)] = []
        if starred {
            ranges = try parseStarredRangeList()
        } else {
            first = try parseString()
        }
        skipIgnorable()
        var prefix: [UInt32] = []
        var relation: [UInt32] = []
        var expansion: [UInt32] = []
        if let c = peek(), c == "|" {
            pos += 1
            skipIgnorable()
            // Before the bar is the pre-context; after it is the
            // relation string that is mapped.
            prefix = first
            relation = try parseString()
            skipIgnorable()
        } else {
            relation = first
        }
        if let c = peek(), c == "/" {
            pos += 1
            skipIgnorable()
            expansion = try parseString()
        }
        return TailoringRelation(relationOperator: op, relation: relation,
                                 starred: starred, ranges: ranges,
                                 prefix: prefix, expansion: expansion)
    }

    /// Parse a starred list: single code points and `-`-separated
    /// ranges. Items are adjacent (no separator); the list ends at
    /// white space or a syntax character (`&`, `=`, `<`, `|`, `/`). An
    /// item may be apostrophe-quoted (a quoted string of one or more
    /// code points, as in the en_US_POSIX tailoring's `<' '-'/'`).
    mutating func parseStarredRangeList() throws -> [(UInt32, UInt32)] {
        var ranges: [(UInt32, UInt32)] = []
        while true {
            skipIgnorable()
            guard let s = peek() else { break }
            // White space or a syntax character ends the list.
            if s == " " || s == "\t" || s == "\n" || s == "\r" { break }
            if s == "&" || s == "=" || s == "<" || s == "|" || s == "/" { break }
            var first = try parseStarredItem()
            var last = first
            skipIgnorable()
            if peek() == "-" {
                pos += 1
                last = try parseStarredItem()
            }
            ranges.append((first, last))
        }
        return ranges
    }

    /// Parse one starred-list item: an escape, an apostrophe-quoted
    /// string, or a single literal scalar. A quoted item yields its code
    /// points; a starred range bound must be a single code point.
    mutating func parseStarredItem() throws -> UInt32 {
        guard let s = peek() else { throw TailoringError("expected a code point") }
        if s == "'" {
            // An apostrophe-quoted string: a complete token. Parse it
            // directly (not via parseString, which concatenates a quoted
            // string with following characters) so `' '-'/'` is two
            // separate bounds and `''` is a literal apostrophe.
            pos += 1 // consume the opening quote
            var result: [UInt32] = []
            while let c = peek() {
                if c == "'" {
                    if peek(1) == "'" {
                        // A doubled apostrophe is a literal apostrophe.
                        result.append(0x27)
                        pos += 2
                        continue
                    }
                    pos += 1 // consume the closing quote
                    break
                }
                if c == "\\" {
                    try appendEscaped(&result)
                    continue
                }
                result.append(c.value)
                pos += 1
            }
            guard result.count == 1 else {
                throw TailoringError("starred list item must be a single code point")
            }
            return result[0]
        }
        return try parseOneStarredScalar()
    }

    /// Parse exactly one code point of a starred list: an escape or a
    /// single literal scalar.
    mutating func parseOneStarredScalar() throws -> UInt32 {
        guard let s = peek() else { throw TailoringError("expected a code point") }
        if s == "\\" {
            var result: [UInt32] = []
            try appendEscaped(&result)
            guard result.count == 1 else {
                throw TailoringError("starred list item must be a single code point")
            }
            return result[0]
        }
        pos += 1
        return s.value
    }

    var isOperatorStart: Bool {
        guard let s = peek() else { return false }
        return s == "=" || s == "<"
    }

    mutating func parseOperator() throws -> (RelationOperator, Bool) {
        guard let s = peek() else { throw TailoringError("expected an operator") }
        let op: RelationOperator
        if s == "=" {
            // The `=` operator is one character; consume it. (The `<`
            // operators are consumed by the loop below.)
            pos += 1
            op = .equal
        } else {
            var count = 0
            while let c = peek(), c == "<" { count += 1; pos += 1 }
            switch count {
            case 1: op = .primaryAfter
            case 2: op = .secondaryAfter
            case 3: op = .tertiaryAfter
            case 4: op = .quaternaryAfter
            default: throw TailoringError("too many '<' in an operator")
            }
        }
        var starred = false
        if let c = peek(), c == "*" { starred = true; pos += 1 }
        return (op, starred)
    }

    /// Parse a string of code points. Stops at white space or at a syntax
    /// character (`=`, `<`, `|`, `/`) outside quotes. Handles apostrophe
    /// quoting and `\\u`/`\\U`/`\\x` escapes.
    mutating func parseString() throws -> [UInt32] {
        var result: [UInt32] = []
        var quoted = false
        while let s = peek() {
            if quoted {
                if s == "'" {
                    // A doubled apostrophe is a literal apostrophe.
                    if peek(1) == "'" {
                        if let cp = scalarValue(of: "'") { result.append(cp) }
                        pos += 2
                        continue
                    }
                    pos += 1
                    quoted = false
                    continue
                }
                if s == "\\" {
                    try appendEscaped(&result)
                    continue
                }
                if let cp = scalarValue(of: s) { result.append(cp) }
                pos += 1
                continue
            }
            // Outside quotes.
            if s == "'" { quoted = true; pos += 1; continue }
            if s == " " || s == "\t" || s == "\n" || s == "\r" { break }
            // The syntax characters terminate a string; a literal one
            // must be quoted or escaped. `&` starts a new chain, so it
            // ends the current relation string even with no whitespace.
            if s == "=" || s == "<" || s == "|" || s == "/" || s == "&" { break }
            if s == "\\" {
                try appendEscaped(&result)
                continue
            }
            if let cp = scalarValue(of: s) { result.append(cp) }
            pos += 1
        }
        if quoted { throw TailoringError("unterminated quoted string") }
        return result
    }

    /// Append the code point(s) starting at a backslash escape.
    mutating func appendEscaped(_ result: inout [UInt32]) throws {
        pos += 1 // consume the backslash
        guard let e = peek() else { throw TailoringError("dangling escape") }
        switch e {
        case "u":
            pos += 1
            var hex = ""
            for _ in 0..<4 {
                guard let h = peek(), isHexDigit(h) else { throw TailoringError("bad \\u escape") }
                hex.unicodeScalars.append(h)
                pos += 1
            }
            if let v = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(v) {
                result.append(scalar.value)
            }
        case "U":
            pos += 1
            var hex = ""
            // \U takes up to eight hex digits (the Java-style
            // \UXXXXXXXX escape for supplementary code points); it stops
            // at the first non-hex character. \u takes exactly four. ICU's
            // collation test data uses the eight-digit form, while a
            // shorter form (e.g. six digits) also denotes the same code
            // point, so read greedily up to eight.
            while hex.count < 8, let h = peek(), isHexDigit(h) {
                hex.unicodeScalars.append(h)
                pos += 1
            }
            guard !hex.isEmpty else { throw TailoringError("bad \\U escape") }
            if let v = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(v) {
                result.append(scalar.value)
            }
        case "t": result.append(9); pos += 1
        case "n": result.append(10); pos += 1
        case "r": result.append(13); pos += 1
        case "x":
            // \xhh: exactly two hex digits.
            pos += 1
            var hex = ""
            for _ in 0..<2 {
                guard let h = peek(), isHexDigit(h) else { throw TailoringError("bad \\x escape") }
                hex.unicodeScalars.append(h)
                pos += 1
            }
            if let v = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(v) {
                result.append(scalar.value)
            }
        default:
            if let cp = scalarValue(of: e) { result.append(cp) }
            pos += 1
        }
    }

    /// The code point of a literal scalar (identity for rule strings).
    func scalarValue(of scalar: Unicode.Scalar) -> UInt32? {
        scalar.value
    }

    /// true for the ASCII hexadecimal digits.
    func isHexDigit(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "0"..."9", "a"..."f", "A"..."F": return true
        default: return false
        }
    }
}