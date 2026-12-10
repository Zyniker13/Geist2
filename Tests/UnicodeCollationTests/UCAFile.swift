import Foundation

/// A parsed UCA conformance file: each line is a sequence of code points,
/// and consecutive lines must compare less than or equal under the
/// weighting under test (UTS #10 section 9).
struct UCAFile {
    let lines: [[UInt32]]

    /// Locate a vendored file under Tests/Conformance relative to this
    /// source file, so the harnesses work from any working directory.
    static func load(_ name: String) throws -> UCAFile {
        let here = URL(fileURLWithPath: #filePath)
        let root = here.deletingLastPathComponent() // UnicodeCollationTests
            .deletingLastPathComponent()            // Tests
            .deletingLastPathComponent()            // repo root
        let url = root.appendingPathComponent("Tests/Conformance/\(name)")
        let text = try String(contentsOf: url, encoding: .utf8)
        var lines: [[UInt32]] = []
        for (number, raw) in text.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            var cps: [UInt32] = []
            for token in line.split(separator: " ") {
                guard let cp = UInt32(token, radix: 16) else {
                    throw NSError(domain: "UCAFile", code: Int(number),
                                  userInfo: [NSLocalizedDescriptionKey: "bad token \(token) on line \(number + 1)"])
                }
                cps.append(cp)
            }
            lines.append(cps)
        }
        return UCAFile(lines: lines)
    }
}