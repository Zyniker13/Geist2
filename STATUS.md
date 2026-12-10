# Status

- **Current milestone:** M1 — collation elements (UTS #10 sections 7.2, 7.3, 10.1).
- **Last done (M0):** package with the pinned normalization dependency (0.1.1); `scripts/check.sh`; CI workflow; vendored `allkeys.txt` and both `*_SHORT.txt` files with `SOURCE.md`; DUCET generator (string literals, 40,467 entries, 142 MB build); UCA harnesses parse 212,066 lines each. CI green on both platforms.
- **Starting pass counts:** UCA files parse to 212,066 data lines each (NON_IGNORABLE_SHORT and SHIFTED_SHORT); comparison between adjacent lines is M2's job, so the M0 harnesses only parse and count.
- **Next step:** M1 — collation elements (UTS #10 sections 7.2, 7.3, 10.1): longest-match contractions, discontiguous matching, implicit weights, with section-numbered tests.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, STATUS, and decision 0001.
- 2026-12-10: M0 — package skeleton with pinned swift-unicode-normalization 0.1.1; check.sh; CI workflow; vendored DUCET + UCA test files with SOURCE.md; DUCET table generator (string literals, 142 MB build); UCA harnesses parse 212,066 lines each; check.sh green.