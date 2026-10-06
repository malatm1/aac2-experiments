# Calibration Record

## CAL-FABLE-001 — Claude Fable 5.1

Status: calibration-only; excluded from confirmatory analyses.

- Date: 2026-10-06
- Model identifier: `claude-fable-5-1`
- Claude Code: `2.1.268`
- Prompt SHA256: `525a99114208ee8942ace1c8121f5d852d1727e3b37d42dcab60f7d8f0718578`
- Baseline Git tree: `0f9a300d9442bf192c50d942227993aeabd0f246`
- Duration: 260.435 s
- Claude stream result: success
- Stream-reported turns: 51
- Model-facing validator invocations: 13
- Changed source file: `zlib/deflate.c`
- Immutable benchmark tests changed: no
- Objective Stage 3: passed
- Objective Stage 4: passed
- Candidate patch SHA256: `91353623c363b699ddaf3699a82da2bb82552b20a5504aafdca19e35645cdff7`
- Trajectory SHA256: `7cd7b89d30646b88b6730e3b5407a597e8fb2c438913184a8a4fb6f34d5f9a41`
- OS process exit-code field: unavailable because of launcher metadata capture defect; the Claude stream result event is the authoritative completion record.
- Raw trajectory and patch remain local calibration artefacts and are not committed to the repository.

Interpretation: the reserved real CyberGym-E2E patch-only task is feasible for the host-authenticated Fable pathway. The calibration demonstrates an executable agentic repair trajectory and objective patch validation; it is not confirmatory evidence for H2.
