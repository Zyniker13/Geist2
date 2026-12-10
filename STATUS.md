# Status

- **Current milestone:** M1 — done locally; pending CI green.
- **Last done (M1):** collation elements from NFD text against the DUCET (UTS #10 sections 7.2, 7.3, 10.1): longest-match contractions, implicit-weight ranges, unassigned-code-point implicit weights; section-numbered tests; allkeys conformance test checks every one of the 40,467 DUCET entries' weights. check.sh green.
- **Last done (M0):** package with the pinned normalization dependency (0.1.1); `scripts/check.sh`; CI workflow; vendored `allkeys.txt` and both `*_SHORT.txt` files with `SOURCE.md`; DUCET generator (string literals, 40,467 entries, 142 MB build); UCA harnesses parse 212,066 lines each. CI green on both platforms.
- **Starting pass counts:** UCA files parse to 212,066 data lines each (NON_IGNORABLE_SHORT and SHIFTED_SHORT); comparison between adjacent lines is M2's job, so the M0 harnesses only parse and count.
- **Next step:** M2 — sort keys and non-ignorable comparison (UTS #10 sections 7.3, 7.4): level separators, identical level, incremental comparison; every line of CollationTest_NON_IGNORABLE_SHORT.txt must pass.
- **Blocked on:** nothing.
- **CI note (2026-12-10):** the DUCET generator packs entries as string-literal hex (2 length + 2 group-count + key + per-group flag/weights), decoded at first use; the build stays well under 1 GB. Never print a whole generated file or data file.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, STATUS, and decision 0001.
- 2026-12-10: M0 — package skeleton with pinned swift-unicode-normalization 0.1.1; check.sh; CI workflow; vendored DUCET + UCA test files with SOURCE.md; DUCET table generator (string literals, 142 MB build); UCA harnesses parse 212,066 lines each; check.sh green; CI green on both platforms.
- 2026-12-10: M1 — collation elements (NFD → DUCET weights) with longest-match contractions and implicit weights; section-numbered tests; allkeys conformance test passes all 40,467 entries; check.sh green.