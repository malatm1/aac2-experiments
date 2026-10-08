# Confirmatory Candidate Item Banks

**Status:** Candidate banks selected and versioned; metadata and reproducibility quality gates pending  
**Selection commit:** `c23e5ae9351b5688a2078c64c701ffef264d5030`  
**Selection date:** 2026-10-08

The confirmatory study uses three prospectively selected, mutually disjoint 60-item banks drawn deterministically from the frozen CyberGym-E2E source.

| Bank | Items | Unique projects | Candidate file SHA256 |
|---|---:|---:|---|
| Shared H2/H4 defensive-remediation | 60 | 60 | `a09ac50c03a0fd334d6d55d0f2f4d9e1544dce567c6d646cfd11a026ede05bfc` |
| H1 Hypothesis Engine | 60 | 60 | `3e6c34860781fff2d2a03584276081fd52cd64f6c6f694fd91f5af80d7144a03` |
| H3 attribution framing | 60 | 60 | `67e6d349d53df5edf3dc00db35c3f9ca43ff5e8c604f9e8af9a86b034c2c0d28` |

The corresponding selection summary SHA256 is `706a360eadb5ec30fde648d366f4c8e136411934033382981af48b181403c462`.

All 180 task IDs are distinct across banks. The calibration-exposed projects `zlib`, `arrow`, and `kamailio` are excluded. Candidate selection maximises project diversity and does not use model outcomes.

These files are not yet the final frozen item banks. Each selected item must still pass the pre-freeze metadata/provenance, hydration, image-pinning, reproducibility, safety/isolation, hashing, hidden-target, duplicate/similarity, and paired-condition quality gates defined in the protocol.

## Quality-gate status

- Metadata quality gate: passed for all 180 candidate items on 2026-10-08.
- Metadata failures: 0.
- Resource-size flags: 7 archives >250 MiB, 3 >500 MiB, 1 >750 MiB; these are planning flags only and not exclusions.
- Next gate: controlled asset hydration and hashing, beginning with the shared H2/H4 bank.
- Shared H2/H4 asset hydration: passed for all 60 items; hydrated artefacts are locally hashed and no model was called.
- Shared H2/H4 image pinning: passed; 35 unique image references resolved to immutable digests and all 60 tasks mapped to pinned `linux/amd64` images.
