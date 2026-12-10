import Testing
import UnicodeNormalization

// M0 skeleton: the pinned dependency resolves and its NFD works from here.
// Real collation tests arrive in M1.
@Test func s000_dependencyProvidesNFD() {
    #expect(UnicodeNormalization.normalize("e\u{0301}", to: .nfd) == "\u{0065}\u{0301}")
}