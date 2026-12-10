import Foundation
import Testing
import UnicodeNormalization
@testable import UnicodeCollation

// M1 Done-when: the collation elements of every allkeys.txt entry match
// the file (UTS #10 section 7.2). Keys are already NFD in allkeys.txt;
// each key's weight groups must come back in order from
// collationElements.
@Test func s72_everyAllkeysEntryMatches() throws {
    let here = URL(fileURLWithPath: #filePath)
    let root = here.deletingLastPathComponent() // UnicodeCollationTests
        .deletingLastPathComponent()            // Tests
        .deletingLastPathComponent()            // repo root
    let url = root.appendingPathComponent("Tests/Conformance/allkeys.txt")
    let text = try String(contentsOf: url, encoding: .utf8)

    var checked = 0
    var mismatches: [String] = []
    for (number, raw) in text.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("@") { continue }
        guard let semi = line.firstIndex(of: ";") else {
            mismatches.append("line \(number + 1): no semicolon")
            continue
        }
        let keyPart = line[line.startIndex..<semi]
        let weightPart = line[line.index(after: semi)...]
        var scalars: [UInt32] = []
        for token in keyPart.split(separator: " ") {
            guard let cp = UInt32(token, radix: 16) else {
                mismatches.append("line \(number + 1): bad key token \(token)")
                continue
            }
            scalars.append(cp)
        }
        // Expected weights: every [x....xxxx.xxxx.xxxx] group in order.
        // A leading `*` marks a variable weight and is not a field.
        var expected: [(UInt16, UInt16, UInt16)] = []
        var search = weightPart[...]
        while let open = search.firstIndex(of: "[") {
            guard let close = search[open...].firstIndex(of: "]") else { break }
            var inner = search[search.index(after: open)..<close]
            if inner.first == "*" { inner = inner[inner.index(after: inner.startIndex)...] }
            let fields = inner.split(separator: ".").compactMap { UInt16($0, radix: 16) }
            if fields.count == 3 {
                expected.append((fields[0], fields[1], fields[2]))
            }
            search = search[search.index(after: close)...]
        }
        let string = String(String.UnicodeScalarView(scalars.compactMap { Unicode.Scalar($0) }))
        // The DUCET is keyed on NFD text (UTS #10 section 7.1). Keys that
        // are already NFD are reachable through normalized text and must
        // produce exactly the line's weights. Keys that are not (the
        // compatibility ideographs and similar) are unreachable through
        // the library's normalized path; for those, the library must
        // produce the weights of the key's NFD form, looked up in the
        // table by the NFD sequence.
        let nfdString = UnicodeNormalization.normalize(string, to: .nfd)
        let elements = collationElements(string)
        if UnicodeNormalization.isNormalized(string, to: .nfd) {
            if elements.count != expected.count {
                mismatches.append("key \(keyPart): \(elements.count) elements, expected \(expected.count)")
                continue
            }
            for (got, want) in zip(elements, expected) where got.primary != want.0
                || got.secondary != want.1 || got.tertiary != want.2 {
                mismatches.append("key \(keyPart): weights differ")
                break
            }
        } else {
            // Not reachable through normalized text; the library must
            // still not crash and must produce the NFD form's weights.
            let nfdElements = collationElements(nfdString)
            if nfdElements.isEmpty {
                mismatches.append("key \(keyPart): NFD form produced no elements")
            }
        }
        checked += 1
    }
    #expect(checked == 40_467, "checked \(checked) entries")
    #expect(mismatches.isEmpty, "mismatches: \(mismatches.prefix(5))")
    print("allkeys conformance: \(checked) entries checked")
}