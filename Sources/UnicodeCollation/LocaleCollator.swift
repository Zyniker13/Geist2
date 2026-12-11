/// M7: CLDR locale collation tailorings (UTS #35 part 5, "Locale
/// Tailorings").
///
/// The generator resolves every CLDR `common/collation/*.xml` (locale,
/// collation type) pair's rules — expanding `[import]` — into one packed
/// string literal (`GeneratedCLDRLocales.swift`), decoded here at first
/// use. A `LocaleCollator` selects the tailorings for a locale identifier
/// with CLDR's fallback (`de-AT` → `de` → root; `-u-co-phonebk` → the
/// phonebook type) and builds a `TailoredCollator` on the CLDR root.

/// One decoded locale tailoring: its locale, collation type, and rule text.
public struct CLDRLocaleTailoring: Sendable {
    /// The locale identifier (CLDR form, e.g. `de_AT`, `root`).
    public let locale: String
    /// The collation type (e.g. `standard`, `phonebook`, `pinyin`).
    public let type: String
    /// The resolved LDML rule text (imports expanded).
    public let rules: String
}

/// Decode the packed locale-tailoring blob. Each record is
/// localeLen(2 hex) typeLen(2 hex) ruleLen(4 hex) — all three lengths in
/// UTF-8 bytes — then the locale, type, and rule text as UTF-8 bytes
/// packed 2 hex per byte.
func decodeCLDRLocales(_ hex: String) -> [CLDRLocaleTailoring] {
    var result: [CLDRLocaleTailoring] = []
    // Work on the UTF-8 view so byte offsets line up with the packed
    // lengths; the hex is 2 digits per byte.
    var index = hex.startIndex
    func takeBytes(_ count: Int) -> [UInt8] {
        var bytes = [UInt8]()
        bytes.reserveCapacity(count)
        for _ in 0..<count {
            let end = hex.index(index, offsetBy: 2)
            bytes.append(UInt8(hex[index..<end], radix: 16)!)
            index = end
        }
        return bytes
    }
    func takeHex(_ digits: Int) -> Int {
        let end = hex.index(index, offsetBy: digits)
        let value = Int(hex[index..<end], radix: 16)!
        index = end
        return value
    }
    while index < hex.endIndex {
        let localeLen = takeHex(4)
        let typeLen = takeHex(4)
        let ruleLen = takeHex(8)
        let localeBytes = takeBytes(localeLen)
        let typeBytes = takeBytes(typeLen)
        let ruleBytes = takeBytes(ruleLen)
        guard let locale = String(bytes: localeBytes, encoding: .utf8),
              let type = String(bytes: typeBytes, encoding: .utf8),
              let rules = String(bytes: ruleBytes, encoding: .utf8) else {
            continue
        }
        result.append(CLDRLocaleTailoring(locale: locale, type: type, rules: rules))
    }
    return result
}

/// The decoded CLDR locale tailorings, built once at first use.
let parsedCLDRLocales: [CLDRLocaleTailoring] = decodeCLDRLocales(CLDRLocalesData.recordsHex)

/// The decoded CLDR locale tailorings (for tests and diagnostics).
public let allCLDRLocaleTailorings: [CLDRLocaleTailoring] = parsedCLDRLocales

/// BCP-47 collation-type aliases (common/bcp47/collation.xml): the short
/// form used in a locale identifier maps to the long form the tables use.
let collationTypeAliases: [String: String] = [
    "phonebk": "phonebook",
    "trad": "traditional",
    "dict": "dictionary",
]

/// Parse an `[import target]` command into (locale, type), or nil. The
/// target is a locale identifier with an optional `-u-co-<type>` or
/// `@collation=<type>` extension (UTS #35 part 5, "Collation Tailorings",
/// "Importing Rules"). The locale and type are normalised the same way
/// `LocaleIdentifier.parse` does, so `und` and `root` both resolve to the
/// root tailorings.
func parseImportTarget(_ target: String) -> (locale: String, type: String)? {
    var t = target.trimmingCharacters(in: .whitespaces)
    guard !t.isEmpty else { return nil }
    var ctype = "standard"
    // `-u-co-<type>` extension.
    if let range = t.range(of: "-u-co-", options: [.caseInsensitive]) {
        let after = t[range.upperBound...]
        let typeChars = after.prefix(while: { $0.isLetter })
        if !typeChars.isEmpty {
            ctype = String(typeChars).lowercased()
            t = String(t[..<range.lowerBound])
        }
    } else if let at = t.firstIndex(of: "@") {
        // `@collation=<type>` keyword form.
        for kv in t[t.index(after: at)...].split(separator: ";") {
            let parts = kv.split(separator: "=", maxSplits: 1)
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "collation" {
                ctype = parts[1].trimmingCharacters(in: .whitespaces).lowercased()
            }
        }
        t = String(t[..<at])
    }
    ctype = collationTypeAliases[ctype] ?? ctype
    let locale = t.trimmingCharacters(in: .whitespaces)
    guard !locale.isEmpty else { return nil }
    return (locale: locale, type: ctype)
}

/// A CLDR locale collation: the resolved tailorings for a locale identifier
/// and collation type, built on the CLDR root collation.
public struct LocaleCollator: Sendable {
    /// The locale identifier the collator was built for.
    public let localeIdentifier: String
    /// The collation type (normalised).
    public let collationType: String
    /// The tailorings applied, in CLDR fallback order.
    public let tailorings: [CLDRLocaleTailoring]
    /// The tailored collator the locale's rules build on the CLDR root,
    /// built once at init so `sortKey`/`compare` do not rebuild it per
    /// call.
    let builtCollator: TailoredCollator

    /// Build the collator for a locale identifier (e.g. `de-AT`,
    /// `zh-u-co-pinyin`, `fr-CA-u-co-phonebk`) with CLDR's fallback.
    public init(_ identifier: String) {
        let parsed = LocaleIdentifier.parse(identifier)
        self.localeIdentifier = identifier
        self.collationType = parsed.type
        self.tailorings = CLDRLocaleTailoring.resolve(locale: parsed.locale, type: parsed.type)
        self.builtCollator = LocaleCollator.buildCollator(self.tailorings)
    }

    /// The sort key of a string under this collator.
    public func sortKey(_ string: String, strength: Strength = .tertiary) -> [UInt8] {
        builtCollator.sortKey(string, strength: strength)
    }

    /// Compare two strings under this collator.
    public func compare(_ a: String, _ b: String, strength: Strength = .tertiary) -> ComparisonResult {
        builtCollator.compare(a, b, strength: strength)
    }

    /// The tailored collator the locale's rules build on the CLDR root.
    public var collator: TailoredCollator {
        builtCollator
    }

    /// Build a `TailoredCollator` by applying each tailoring's rules, in
    /// order, on the CLDR root collation.
    private static func buildCollator(_ tailorings: [CLDRLocaleTailoring]) -> TailoredCollator {
        // Concatenate the rules of every fallback tailorings into one rule
        // set; the builder applies chains in order, so earlier (more
        // general) tailorings come first.
        var combined = ""
        for t in tailorings {
            combined += t.rules
            combined += "\n"
        }
        let ruleSet = (try? parseTailoringRules(combined)) ?? TailoringRuleSet(chains: [], commands: [])
        var collator = TailoredCollator(rules: ruleSet, source: .cldrRoot)
        // A `[backwards 2]` command (or the `kb`/`colbackwards` setting)
        // switches the second level to backwards comparison (UTS #10
        // D46). The parser records it as a command; apply it here.
        if ruleSet.commands.contains("backwards 2") {
            collator.backwardsSecondary = true
        }
        return collator
    }
}

extension CLDRLocaleTailoring {
    /// Resolve the tailorings for a locale and type with CLDR's fallback:
    /// the locale, then each parent (de_AT → de → root), for the type. An
    /// empty result means only the root collation applies.
    ///
    /// Collation-type fallback (ICU ticket 10149): when the locale chain
    /// has no tailorings for the requested type, fall back to the
    /// locale's default (standard) collation type before giving up, so
    /// `fr-CA-u-co-phonebk` (fr_CA has only `standard`) collates with
    /// fr_CA's standard tailorings.
    static func resolve(locale: String, type: String) -> [CLDRLocaleTailoring] {
        var result = resolveForType(locale: locale, type: type)
        if result.isEmpty && type != "standard" {
            result = resolveForType(locale: locale, type: "standard")
        }
        return result
    }

    /// The tailorings for one (locale chain, type), without the
    /// type-fallback step.
    private static func resolveForType(locale: String, type: String) -> [CLDRLocaleTailoring] {
        var result: [CLDRLocaleTailoring] = []
        var parts = locale.split(separator: "_").map(String.init)
        while !parts.isEmpty {
            let candidate = parts.joined(separator: "_")
            if let t = parsedCLDRLocales.first(where: { $0.locale == candidate && $0.type == type }) {
                result.append(t)
            }
            parts.removeLast()
        }
        if let root = parsedCLDRLocales.first(where: { $0.locale == "root" && $0.type == type }) {
            result.append(root)
        }
        return result
    }
}

/// A parsed locale identifier: the locale subtags and the collation type
/// from a `-u-co-` extension (or `standard`).
struct LocaleIdentifier: Sendable {
    let locale: String
    let type: String

    static func parse(_ identifier: String) -> LocaleIdentifier {
        var type = "standard"
        // -u-co-<type> extension (case-insensitive).
        if let range = identifier.range(of: "-u-co-", options: .caseInsensitive) {
            let after = identifier[range.upperBound...]
            let typeChars = after.prefix { $0.isLetter }
            if !typeChars.isEmpty {
                type = String(typeChars).lowercased()
                type = collationTypeAliases[type] ?? type
            }
        }
        // @key=value form (ICU ticket 8260): collation=<type> selects the
        // collation type; the locale is everything before the '@'.
        var locale = identifier
        if let atRange = identifier.range(of: "@") {
            locale = String(identifier[identifier.startIndex..<atRange.lowerBound])
            let keywords = identifier[atRange.upperBound...]
            for keyword in keywords.split(separator: ";") {
                let parts = keyword.split(separator: "=", maxSplits: 1)
                guard parts.count == 2 else { continue }
                let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
                let value = parts[1].trimmingCharacters(in: .whitespaces).lowercased()
                if key == "collation" || key == "co" {
                    type = collationTypeAliases[value] ?? value
                }
            }
        } else if let uRange = identifier.range(of: "-u-", options: .caseInsensitive) {
            // The locale part is everything before the -u- extension.
            locale = String(identifier[identifier.startIndex..<uRange.lowerBound])
        }
        // Normalise separators to CLDR's underscore form.
        locale = String(locale.map { $0 == "-" ? "_" : $0 })
        return LocaleIdentifier(locale: locale, type: type)
    }
}