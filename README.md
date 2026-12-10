# swift-unicode-collation

Unicode collation for Swift that sorts the same everywhere: the Unicode Collation Algorithm (UTS #10) with the DUCET and the CLDR root collation, sort keys, every UTS #35 collation setting (strength, alternate handling, backwards secondary, case level, case first, numeric ordering, and script reordering), the LDML tailoring rule syntax, and every CLDR locale tailoring. It is held to the conformance files from Unicode, the conformance files from CLDR, and ICU's collation tests, all for one pinned Unicode version. Works on macOS, iOS, and Linux.

Status: early development. See `ROADMAP.md` and `STATUS.md`. License: MIT.
