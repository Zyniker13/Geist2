import Foundation
import Testing
@testable import UnicodeCollation

// M7: the CLDR locale collation tailorings (UTS #35 part 5, "Locale
// Tailorings"), run through the ICU collationtest.txt `@ locale` blocks.
// Each block's locale identifier selects the CLDR tailorings (with CLDR's
// fallback) and builds a collator on the CLDR root; each `* compare`
// section's lines then compare under it. A block that fails is listed in
// expected-failures.txt with its line number and reason (ROADMAP), never
// skipped silently.
@Test func s35_localeBlocks() throws {
    let test = try CollationTest.load("collationtest.txt")
    let expected = try ExpectedFailures.load()
    var passed = 0
    var expectedFailures = 0
    var failed: [String] = []
    var newlyPassing: [Int] = []
    var blocksRun = 0
    var blocksSkipped = 0

    for section in test.sections {
        guard let identifier = section.localeIdentifier else { continue }
        // Skip blocks whose lines carry surrogates (not representable).
        if section.lines.contains(where: { $0.hadSurrogate }) {
            blocksSkipped += 1
            continue
        }
        blocksRun += 1
        let collator = LocaleCollator(identifier)
        // The section's `% strength=` attribute caps the comparison
        // strength, as in the rules harness.
        let sectionStrength: Strength?
        if let s = section.attributes["strength"] {
            switch s {
            case "primary": sectionStrength = .primary
            case "secondary": sectionStrength = .secondary
            case "tertiary": sectionStrength = .tertiary
            case "quaternary": sectionStrength = .quaternary
            case "identical": sectionStrength = .identical
            default: sectionStrength = nil
            }
        } else {
            sectionStrength = nil
        }
        var blockHasFailure = false
        var previous: String?
        for (relation, level, text, _) in section.lines {
            var strength: Strength
            if relation == "=" {
                strength = sectionStrength ?? .tertiary
            } else if let level = level {
                switch level {
                case 1: strength = .primary
                case 2: strength = .secondary
                case 3: strength = .tertiary
                case 4: strength = .quaternary
                default: strength = .identical
                }
                if let cap = sectionStrength {
                    strength = minStrength(strength, cap)
                }
            } else {
                strength = sectionStrength ?? .tertiary
            }
            if relation == "=" {
                if let prev = previous {
                    let same = collator.compare(prev, text, strength: strength) == .orderedSame
                    if !same { blockHasFailure = true }
                }
                previous = text
            } else {
                guard let prev = previous else { previous = text; continue }
                let ascending = collator.compare(prev, text, strength: strength) == .orderedAscending
                if !ascending { blockHasFailure = true }
                previous = text
            }
        }
        if expected.contains(section.lineNumber) {
            if blockHasFailure {
                expectedFailures += 1
            } else {
                newlyPassing.append(section.lineNumber)
            }
        } else {
            if blockHasFailure {
                failed.append("line \(section.lineNumber) locale \(identifier)")
            } else {
                passed += 1
            }
        }
    }
    print("locale blocks: \(blocksRun) run, \(blocksSkipped) skipped; \(passed) passed, \(expectedFailures) expected failures, \(failed.count) unexpected")
    for reason in failed.prefix(10) { print("FAIL: \(reason)") }
    #expect(newlyPassing.isEmpty, "expected failures now passing at lines \(newlyPassing)")
    #expect(failed.isEmpty, "\(failed.count) unexpected failures")
}

// M7 Done-when (ROADMAP): a test builds every CLDR locale and collation
// type without an error. Each resolved tailoring's rule text must parse
// and build into a collator; a parse or build error is a failure.
@Test func s35_everyCLDRLocaleAndTypeBuilds() throws {
    var built = 0
    var failed: [String] = []
    for tailoring in allCLDRLocaleTailorings {
        let key = "\(tailoring.locale)/\(tailoring.type)"
        do {
            let ruleSet = try parseTailoringRules(tailoring.rules)
            _ = TailoredCollator(rules: ruleSet, source: .cldrRoot)
            built += 1
        } catch {
            failed.append("\(key): \(error)")
        }
    }
    print("locale tailorings built: \(built)/\(allCLDRLocaleTailorings.count)")
    for reason in failed.prefix(10) { print("BUILD FAIL: \(reason)") }
    #expect(failed.isEmpty, "\(failed.count) locale tailorings failed to build")
}

/// The lower of two strengths (the section's strength caps a `<N` line).
private func minStrength(_ a: Strength, _ b: Strength) -> Strength {
    func rank(_ s: Strength) -> Int {
        switch s {
        case .primary: return 1
        case .secondary: return 2
        case .tertiary: return 3
        case .quaternary: return 4
        case .identical: return 5
        }
    }
    return rank(a) <= rank(b) ? a : b
}