/// M6: parsing LDML collation tailoring rules (UTS #35 part 5,
/// "Collation Tailorings").
///
/// The parser reads a sequence of rule chains. A chain is a reset
/// (`& string`) followed by one or more relations. A relation is an
/// operator (`=`, `<`, `<<`, `<<<`, `<<<<`, optionally starred with `*`)
/// applied to a relation string that may carry a prefix (`| context`)
/// and an expansion (`/ ext`). Strings are sequences of code points,
/// written as literals, `\uhhhh`/`\U00hhhhhh` escapes, or apostrophe-
/// quoted text.

/// Parse a sequence of LDML collation tailoring rules from `source`.
/// Returns the rules in order. Throws on a syntax error.
public func parseTailoringRules(_ source: String) throws -> [TailoringRule] {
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
    mutating func advance() { pos += 1 }
    mutating func skipIgnorable() {
        while let s = peek() {
            if s == " " || s == "\t" || s == "\n" || s == "\r" {
                pos += 1
            } else if s == "#" {
                // A comment runs to the end of the line.
                while let c = peek(), c != "\n" { pos += 1 }
            } else {
                break
            }
        }
    }

    mutating func parse() throws -> [TailoringRule] {
        var rules: [TailoringRule] = []
        while true {
            skipIgnorable()
            if isAtEnd { break }
            guard let s = peek(), s == "&" else {
                throw TailoringError("expected '&' at a reset position")
            }
            pos += 1
            skipIgnorable()
            let reset = try parseString()
            skipIgnorable()
            while !isAtEnd, isOperatorStart {
                let (op, starred) = try parseOperator()
                skipIgnorable()
                var relation = try parseString()
                skipIgnorable()
                var prefix: [UInt32] = []
                var expansion: [UInt32] = []
                if let c = peek(), c == "|" {
                    pos += 1
                    skipIgnorable()
                    prefix = try parseString()
                    skipIgnorable()
                }
                if let c = peek(), c == "/" {
                    pos += 1
                    skipIgnorable()
                    expansion = try parseString()
                }
                rules.append(TailoringRule(reset: reset, relationOperator: op,
                                           relation: relation, starred: starred,
                                           prefix: prefix, expansion: expansion))
                skipIgnorable()
            }
        }
        return rules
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
    /// quoting and `\\u`/`\\U` escapes.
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
            // must be quoted or escaped.
            if s == "=" || s == "<" || s == "|" || s == "/" { break }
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
            for _ in 0..<6 {
                guard let h = peek(), isHexDigit(h) else { throw TailoringError("bad \\U escape") }
                hex.unicodeScalars.append(h)
                pos += 1
            }
            if let v = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(v) {
                result.append(scalar.value)
            }
        case "t": result.append(9); pos += 1
        case "n": result.append(10); pos += 1
        case "r": result.append(13); pos += 1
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