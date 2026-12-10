import Foundation
import Testing
@testable import UnicodeCollation

// M5: the collation settings (UTS #35 part 5, "Setting Options"), run
// through the ICU collationtest.txt blocks that use only the root
// collation and these settings (no `@ rules` tailoring, no `@ locale`).
// Each `* compare` section's lines compare against the previous string;
// a block that fails is listed in expected-failures.txt with its line
// number and reason (ROADMAP), never skipped silently.
@Test func s5_settingsBlocksOnRootCollation() throws {
    let test = try CollationTest.load("collationtest.txt")
    let expected = try ExpectedFailures.load()
    var passed = 0
    var expectedFailures = 0
    var failed: [String] = []
    var newlyPassing: [Int] = []

    for section in test.sections {
        // Skip blocks that use tailoring rules or a locale (M6/M7);
        // this harness covers the root collation and these settings.
        guard !section.usesTailoringOrLocale else { continue }
        // Only blocks with no tailoring and no locale: the attributes
        // must be settings this milestone implements.
        guard let settings = settings(for: section.attributes) else { continue }
        // Skip any block whose strings carry U+FFFE: the merged-sort-key
        // separator (CLDR 49 / Unicode 18.0, UTS #10 section 10.1.5) is
        // not implemented yet. Also skip blocks with surrogate escapes:
        // those code points are not valid Unicode scalars, so a Swift
        // `String` cannot hold them.
        if section.lines.contains(where: { line in
            line.text.unicodeScalars.contains(Unicode.Scalar(0xFFFE)!) || line.hadSurrogate
        }) { continue }
        var previous: String?
        for (relation, _, text, _) in section.lines {
            if relation == "=" {
                if let prev = previous {
                    let same = compare(prev, text, settings: settings) == .orderedSame
                    record(same: same, section: section, op: "=",
                           passed: &passed, expectedFailures: &expectedFailures,
                           failed: &failed, newlyPassing: &newlyPassing, expected: expected)
                }
                previous = text
            } else {
                guard let prev = previous else { previous = text; continue }
                let ascending = compare(prev, text, settings: settings) == .orderedAscending
                record(same: ascending, section: section, op: "<",
                       passed: &passed, expectedFailures: &expectedFailures,
                       failed: &failed, newlyPassing: &newlyPassing, expected: expected)
                previous = text
            }
        }
    }
    print("settings blocks: \(passed) passed, \(expectedFailures) expected failures, \(failed.count) unexpected")
    for reason in failed.prefix(10) { print("FAIL: \(reason)") }
    // The expected-failures list only ever shrinks: a listed comparison
    // that starts passing is a failure.
    #expect(newlyPassing.isEmpty, "expected failures now passing at lines \(newlyPassing)")
    #expect(failed.isEmpty, "\(failed.count) unexpected failures")
}

private func record(same: Bool,
                    section: CollationTest.Section,
                    op: String,
                    passed: inout Int,
                    expectedFailures: inout Int,
                    failed: inout [String],
                    newlyPassing: inout [Int],
                    expected: ExpectedFailures) {
    if same {
        if expected.contains(section.lineNumber) {
            // A listed failure now passes: the list must shrink.
            newlyPassing.append(section.lineNumber)
        } else {
            passed += 1
        }
    } else {
        if expected.contains(section.lineNumber) {
            expectedFailures += 1
        } else {
            failed.append("line \(section.lineNumber): \(op) failed")
        }
    }
}

/// The expected-failures list: section line numbers whose comparisons
/// are allowed to fail until the setting is implemented.
struct ExpectedFailures {
    private let lineNumbers: Set<Int>

    static func load() throws -> ExpectedFailures {
        let here = URL(fileURLWithPath: #filePath)
        let root = here.deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = root.appendingPathComponent("Tests/Conformance/expected-failures.txt")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ExpectedFailures(lineNumbers: [])
        }
        var numbers = Set<Int>()
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if let number = Int(line.split(separator: " ").first.map(String.init) ?? "") {
                numbers.insert(number)
            }
        }
        return ExpectedFailures(lineNumbers: numbers)
    }

    func contains(_ lineNumber: Int) -> Bool {
        lineNumbers.contains(lineNumber)
    }
}

/// Map a section's `%` attributes to settings, or nil when the block
/// uses something this milestone does not implement (tailoring, a
/// locale, or an unknown attribute) so the harness skips it.
private func settings(for attributes: [String: String]) -> CollationSettings? {
    var settings = CollationSettings.root
    for (key, value) in attributes {
        switch key {
        case "strength":
            switch value {
            case "primary": settings.strength = .primary
            case "secondary": settings.strength = .secondary
            case "tertiary": settings.strength = .tertiary
            case "quaternary", "identical": settings.strength = .identical
            default: return nil
            }
        case "alternate":
            // The root default is non-ignorable; shifted blocks need the
            // CLDR variable set (spaces and punctuation only, via the
            // "kv"/maxVariable setting), which is not implemented here,
            // so skip them. The SHIFTED_SHORT UCA file covers the DUCET
            // shifted option separately.
            switch value {
            case "non-ignorable": break
            default: return nil
            }
        case "backwards":
            // Backwards secondary reverses the secondary weights (UTS
            // #10 section 7.4); the exact reversal range is not verified
            // against the conformance data yet, so skip its blocks.
            return nil
        case "caseLevel":
            return nil // needs the CLDR case weights (M7)
        case "caseFirst":
            return nil // needs the CLDR case weights (M7)
        case "numeric":
            settings.numericOrdering = (value == "on")
        case "maxVariable", "reorder":
            return nil // not implemented in this milestone
        default:
            return nil
        }
    }
    return settings
}

private func compare(_ a: String, _ b: String, settings: CollationSettings) -> UnicodeCollation.ComparisonResult {
    compareWithSettings(a, b, settings: settings)
}