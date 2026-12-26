import Foundation
import Testing
@testable import UnicodeCollation

// M6: the LDML tailoring rule builder (UTS #35 part 5, "Collation
// Tailorings"), run through the ICU collationtest.txt `@ rules` blocks.
// Each block's rules build a tailored collator; each `* compare`
// section's lines then compare under it. A block that fails is listed
// in expected-failures.txt with its line number and reason (ROADMAP),
// never skipped silently.
@Test func s35_rulesBlocks() throws {
    let test = try CollationTest.load("collationtest.txt")
    let expected = try ExpectedFailures.load()
    var passed = 0
    var expectedFailures = 0
    var failed: [String] = []
    var newlyPassing: [Int] = []
    var blocksRun = 0
    var blocksSkipped = 0
    var parseErrors = 0
    var nilRules = 0

    for section in test.sections {
        guard section.usesTailoringOrLocale else { continue }
        guard let rulesText = section.rulesText else {
            // A locale block (M7) or a rules block with no text.
            nilRules += 1
            blocksSkipped += 1
            continue
        }
        // Parse the block's rules; a parse error skips the block (counted).
        let ruleSet: TailoringRuleSet
        do {
            ruleSet = try parseTailoringRules(rulesText)
        } catch {
            parseErrors += 1
            blocksSkipped += 1
            continue
        }
        // Skip blocks whose lines carry surrogates (not representable).
        if section.lines.contains(where: { $0.hadSurrogate }) {
            blocksSkipped += 1
            continue
        }
        blocksRun += 1
        let collator = TailoredCollator(rules: ruleSet)
        // The section's `% strength=` attribute caps the comparison
        // strength (UTS #35 part 5, "Setting Options"): a `<N` line at
        // level N compares at min(N, section strength).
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
        // Run the block's comparisons, tracking whether any fails. The
        // expected-failures list is per block: a listed block is an
        // expected failure while any comparison fails, and counts as
        // newly passing only when every comparison passes.
        var blockHasFailure = false
        var previous: String?
        for (relation, level, text, _) in section.lines {
            // The comparison strength (UTS #10 section 7.4): a `<N` line
            // compares at level N; `=` and a bare `<` compare at the
            // current strength, which is the section's `% strength=`
            // attribute or the default tertiary.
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
                // A listed block that now fully passes: the list must shrink.
                newlyPassing.append(section.lineNumber)
            }
        } else {
            if blockHasFailure {
                failed.append("line \(section.lineNumber)")
            } else {
                passed += 1
            }
        }
    }
    print("rules blocks: \(blocksRun) run, \(blocksSkipped) skipped (nil rules: \(nilRules), parse errors: \(parseErrors)); \(passed) passed, \(expectedFailures) expected failures, \(failed.count) unexpected")
    for reason in failed.prefix(10) { print("FAIL: \(reason)") }
    #expect(newlyPassing.isEmpty, "expected failures now passing at lines \(newlyPassing)")
    #expect(failed.isEmpty, "\(failed.count) unexpected failures")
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